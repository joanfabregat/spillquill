import CoreAI
import Foundation
import SpillQuillCore

/// Runs SpillCheck, our language model that corrects text, with Core AI on this Mac's GPU.
@available(macOS 27.2, *)
actor SpillCheck: TextCompleting {
    /// "<|im_end|>" and "<|endoftext|>".
    private static let ends: Set<Int32> = [248_046, 248_044]

    private let model: URL
    private let tokenizer: URL
    private var loading: Task<Loaded, any Error>?

    init(model: URL, tokenizer: URL) {
        self.model = model
        self.tokenizer = tokenizer
    }

    /// Loads the model into memory, and uses it once, because the first answer takes longer. macOS fits the model to
    /// this Mac the first time, which takes some seconds.
    func prepare() async throws {
        let loaded = try await loaded()
        _ = try await loaded.answer(to: "Hi", limit: 1)
    }

    /// Gives the memory back.
    func unload() {
        loading?.cancel()
        loading = nil
    }

    /// Deletes what macOS made of the model to fit it to this Mac, which is as large as the model itself.
    func deleteCache() throws {
        unload()
        try AIModelCache.default.deleteEntries(for: model)
    }

    func complete(_ prompt: String) async throws -> String {
        try await loaded().answer(to: prompt)
    }

    private func loaded() async throws -> Loaded {
        if let loading { return try await loading.value }
        let task = Task.detached { [model, tokenizer] in try await Loaded(model: model, tokenizer: tokenizer) }
        loading = task
        do {
            return try await task.value
        } catch {
            // The next text tries again, unless something else happened in the meantime.
            if loading == task { loading = nil }
            throw error
        }
    }

    /// The model in memory. It reads the prompt with one function, and writes the answer with the other, one token
    /// at a time.
    private struct Loaded: Sendable {
        private let tokenizer: Tokenizer
        private let read: InferenceFunction
        private let write: InferenceFunction
        private let tokens: (name: String, shape: NDArrayDescriptor)
        private let positions: (name: String, shape: NDArrayDescriptor)
        /// What the model remembers of the text so far.
        private let states: [(name: String, shape: NDArrayDescriptor)]
        private let output: String

        init(model url: URL, tokenizer: URL) async throws {
            self.tokenizer = try Tokenizer(contentsOf: tokenizer)
            var options = SpecializationOptions(preferredComputeUnitKind: .gpu)
            // Texts of all lengths come in.
            options.expectFrequentReshapes = true
            let model = try await AIModel(contentsOf: url, options: options)
            guard let read = try model.loadFunction(named: "prefill"), let write = try model.loadFunction(named: "main"),
                  let output = write.descriptor.outputNames.first else { throw CocoaError(.fileReadCorruptFile) }
            (self.read, self.write, self.output) = (read, write, output)
            func shape(_ descriptor: InferenceValue.Descriptor?) throws -> NDArrayDescriptor {
                guard case .ndArray(let shape) = descriptor else { throw CocoaError(.fileReadCorruptFile) }
                return shape
            }
            let descriptor = write.descriptor
            tokens = ("input_ids", try shape(descriptor.inputDescriptor(of: "input_ids")))
            positions = ("position_ids", try shape(descriptor.inputDescriptor(of: "position_ids")))
            states = try descriptor.stateNames.map { ($0, try shape(descriptor.stateDescriptor(of: $0))) }
            guard states.count == 4 else { throw CocoaError(.fileReadCorruptFile) }
        }

        /// - Parameter limit: the most tokens to write. A correction is hardly ever longer than the text.
        func answer(to prompt: String, limit: Int? = nil) async throws -> String {
            let prompt = tokenizer.encode(prompt)
            guard let last = prompt.last else { return "" }
            let limit = limit ?? prompt.count + 32
            // In steps, so that Core AI meets the same sizes again.
            let room = (prompt.count + limit + 511) / 512 * 512
            // One by one, because Core AI borrows each of them while it runs.
            var memory0 = NDArray(zeros: states[0].shape, room: room)
            var memory1 = NDArray(zeros: states[1].shape, room: room)
            var memory2 = NDArray(zeros: states[2].shape, room: room)
            var memory3 = NDArray(zeros: states[3].shape, room: room)
            var done = 0

            func run(_ function: InferenceFunction, _ next: [Int32]) async throws -> NDArray? {
                try Task.checkCancellation()
                var views = InferenceFunction.MutableViews()
                views.insert(&memory0, for: states[0].name)
                views.insert(&memory1, for: states[1].name)
                views.insert(&memory2, for: states[2].name)
                views.insert(&memory3, for: states[3].name)
                done += next.count
                var outputs = try await function.run(
                    inputs: [
                        tokens.name: NDArray(next, tokens.shape),
                        positions.name: NDArray(Array(0..<Int32(done)), positions.shape),
                    ],
                    states: views
                )
                return outputs.remove(output)?.ndArray
            }

            if prompt.count > 1 { _ = try await run(read, Array(prompt.dropLast())) }
            var answer: [Int32] = []
            var next = last
            while answer.count < limit {
                guard let scores = try await run(write, [next]) else { throw CocoaError(.fileReadCorruptFile) }
                next = scores.best
                if SpillCheck.ends.contains(next) { break }
                answer.append(next)
            }
            return tokenizer.decode(answer)
        }
    }
}

@available(macOS 27.2, *)
private extension NDArray {
    /// - Parameter room: how many tokens fit, where the model leaves that open.
    init(zeros descriptor: NDArrayDescriptor, room: Int) {
        let descriptor = descriptor.hasDynamicShape
            ? descriptor.resolvingDynamicDimensions(descriptor.shape.map { $0 < 0 ? room : $0 }) : descriptor
        self.init(descriptor: descriptor)
        let size = descriptor.minimumByteCount
        mutableRawView().withUnsafeMutableBytes { bytes, _, _ in _ = memset(bytes, 0, size) }
    }

    init(_ numbers: [Int32], _ descriptor: NDArrayDescriptor) {
        self.init(descriptor: descriptor.resolvingDynamicDimensions([1, numbers.count]))
        var view = mutableView(as: Int32.self)
        view.copyElements(fromContentsOf: numbers)
    }

    /// The token with the highest score. The scores have the shape [1, 1, vocabulary].
    var best: Int32 {
        let count = shape.last ?? 0
        return view(as: Float16.self).withUnsafePointer { scores, _, _ in
            var best = 0
            for index in 0..<count where scores[index] > scores[best] { best = index }
            return Int32(best)
        }
    }
}
