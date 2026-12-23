@preconcurrency import CoreML

/// The two small parts of the model that write the text. A style of writing is another pair of them, for the same encoder.
struct WritingParts: Sendable {
    let decoder: MLModel
    let joint: MLModel

    init(folder: URL) async throws {
        // They are tiny, and called for every word: sending them anywhere else takes longer than running them.
        async let decoder = MLModel.load(contentsOf: folder.appending(path: "Decoder.mlmodelc"), configuration: .on(.cpuOnly))
        async let joint = MLModel.load(contentsOf: folder.appending(path: "JointDecisionv3.mlmodelc"), configuration: .on(.cpuOnly))
        (self.decoder, self.joint) = try await (decoder, joint)
    }
}

/// Parakeet on Core ML.
///
/// The encoder takes pieces of a fixed length, so it comes in several. They are functions of one model, called "s15" for
/// 15 seconds and so on, and share their weights.
struct CoreMLModel: Listener {
    /// One length of the encoder, with the part in front of it that turns sound into an image of its frequencies.
    struct Window: Sendable {
        let samples: Int
        let preprocessor: MLModel
        let encoder: MLModel
    }

    enum Place {
        /// Fastest, but the system may need minutes to prepare the model for it.
        case neuralEngine
        /// Ready in about two seconds.
        case processor

        var units: MLComputeUnits { self == .neuralEngine ? .cpuAndNeuralEngine : .cpuOnly }
        /// One is enough for a stand-in, and loads in half the time.
        var lengths: [Int] { self == .neuralEngine ? [15, 30] : [15] }
    }

    let windows: [Window]
    let vocabulary: Vocabulary
    var parts: WritingParts
    var limit: Int { windows.last!.samples }

    init(folder: URL, on place: Place) async throws {
        var windows: [Window] = []
        // One after the other: the first time, each is fitted to this device, which takes a while and a lot of memory.
        for length in place.lengths {
            windows.append(Window(
                samples: length * Audio.rate,
                preprocessor: try await MLModel.load(
                    contentsOf: folder.appending(path: "Preprocessor_\(length).mlmodelc"), configuration: .on(.cpuOnly)),
                encoder: try await MLModel.load(
                    contentsOf: folder.appending(path: "Encoder.mlmodelc"),
                    configuration: .on(place.units, function: "s\(length)"))))
        }
        self.windows = windows
        parts = try await WritingParts(folder: folder)
        vocabulary = try Vocabulary(contentsOf: folder.appending(path: "parakeet_v3_vocab.json"))
    }

    func tokens(in samples: ArraySlice<Float>, bias: DictionaryBias?) throws -> [Token] {
        guard let window = windows.first(where: { $0.samples >= samples.count }) else { throw CocoaError(.coderInvalidValue) }
        return try autoreleasepool {
            let input = try MLMultiArray(shape: [1, NSNumber(value: window.samples)], dataType: .float32)
            input.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in
                let end = buffer.update(fromContentsOf: samples)
                buffer[end...].update(repeating: 0)
            }
            let image = try window.preprocessor.prediction(from: Features([
                "audio_signal": input, "audio_length": try MLMultiArray([Int32(samples.count)]),
            ]))
            let heard = try window.encoder.prediction(from: Features([
                "mel": try image.array("mel"), "mel_length": try image.array("mel_length"),
            ]))
            var writer = try CoreMLWriter(
                heard: try heard.array("encoder"), frames: try heard.array("encoder_length")[0].intValue, parts: parts)
            return try GreedyDecoder.tokens(from: &writer, bias: bias)
        }
    }
}

private struct CoreMLWriter: Writer {
    let frames: Int
    private let heard: MLMultiArray
    private let parts: WritingParts
    private let token: MLMultiArray
    private let tokenCount: MLMultiArray
    private let step: MLMultiArray
    /// What the model remembers of the text so far.
    private var memory: (h: MLMultiArray, c: MLMultiArray)
    private var written: MLMultiArray?

    init(heard: MLMultiArray, frames: Int, parts: WritingParts) throws {
        guard heard.dataType == .float32, heard.shape.count == 3 else { throw CocoaError(.coderInvalidValue) }
        (self.heard, self.parts) = (heard, parts)
        self.frames = min(frames, heard.shape[2].intValue)
        token = try MLMultiArray(shape: [1, 1], dataType: .int32)
        tokenCount = try MLMultiArray([Int32(1)])
        step = try MLMultiArray(shape: [1, heard.shape[1], 1], dataType: .float32)
        memory = (try .zeros([2, 1, 640]), try .zeros([2, 1, 640]))
    }

    mutating func wrote(_ id: Int) throws {
        token[0] = NSNumber(value: id)
        let output = try parts.decoder.prediction(from: Features([
            "targets": token, "target_length": tokenCount, "h_in": memory.h, "c_in": memory.c,
        ]))
        memory = (try output.array("h_out"), try output.array("c_out"))
        written = try output.array("decoder")
    }

    mutating func decision(at frame: Int) throws -> Decision {
        guard let written else { throw CocoaError(.coderInvalidValue) }
        let (across, along) = (heard.strides[1].intValue, heard.strides[2].intValue)
        heard.withUnsafeBufferPointer(ofType: Float.self) { source in
            step.withUnsafeMutableBufferPointer(ofType: Float.self) { target, _ in
                for index in target.indices { target[index] = source[index * across + frame * along] }
            }
        }
        let output = try parts.joint.prediction(from: Features(["encoder_step": step, "decoder_step": written]))
        let ids = try output.array("top_k_ids"), scores = try output.array("top_k_logits")
        return Decision(
            token: try output.array("token_id")[0].intValue, probability: try output.array("token_prob")[0].floatValue,
            duration: try output.array("duration")[0].intValue,
            candidates: { (0..<ids.count).map { (ids[$0].intValue, scores[$0].floatValue) } })
    }
}

/// Input for a model. Faster than Core ML's own dictionary, which matters for the parts that run for every word.
private final class Features: MLFeatureProvider {
    private let arrays: [String: MLMultiArray]
    init(_ arrays: [String: MLMultiArray]) { self.arrays = arrays }
    var featureNames: Set<String> { Set(arrays.keys) }
    func featureValue(for name: String) -> MLFeatureValue? { arrays[name].map(MLFeatureValue.init(multiArray:)) }
}

private extension MLFeatureProvider {
    func array(_ name: String) throws -> MLMultiArray {
        guard let array = featureValue(for: name)?.multiArrayValue else { throw CocoaError(.coderValueNotFound) }
        return array
    }
}

private extension MLMultiArray {
    static func zeros(_ shape: [NSNumber]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape, dataType: .float32)
        array.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in buffer.update(repeating: 0) }
        return array
    }
}

private extension MLModelConfiguration {
    static func on(_ units: MLComputeUnits, function: String? = nil) -> MLModelConfiguration {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        configuration.functionName = function
        return configuration
    }
}
