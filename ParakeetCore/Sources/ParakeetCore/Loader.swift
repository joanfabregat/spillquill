import Foundation

/// Keeps a model that can take minutes to load, and a stand-in that is ready at once.
///
/// The first time, and again after some system updates, the system fits the model to the Neural Engine. That can take
/// several minutes, and starts over when the app quits. Nobody should wait for it with a dictation.
actor Loader<Model: Sendable> {
    typealias Load = @Sendable () async throws -> Model

    private let patience: Duration
    private let load: Load
    private let loadStandIn: Load
    private var loaded: Model?
    private var loading: Task<Model, any Error>?
    private var standIn: Task<Model, any Error>?
    private var isWanted = false
    private var useStandInFrom: ContinuousClock.Instant?

    /// `patience` is how long to wait for the model, once the stand-in is there.
    init(patience: Duration = .seconds(1), load: @escaping Load, standIn: @escaping Load) {
        (self.patience, self.load, loadStandIn) = (patience, load, standIn)
    }

    /// The model itself, however long it takes.
    func best() async throws -> Model {
        isWanted = true
        if let loaded { return loaded }
        return try await start().value
    }

    /// The model if it is there soon, and otherwise the stand-in, while the model goes on loading.
    func soonest() async throws -> Model {
        isWanted = true
        if let loaded { return loaded }
        let loading = start()
        _ = await standIn?.result
        let end = useStandInFrom ?? .now + patience
        useStandInFrom = end
        if await Self.ends(loading, until: end), let model = try? await loading.value { return model }
        if let loaded { return loaded }
        let task = startStandIn()
        do {
            return try await task.value
        } catch {
            // Try again next time, unless another attempt has started already.
            if standIn == task { standIn = nil }
            throw error
        }
    }

    /// Gives the memory back. Loading that has started goes on: the system keeps what it prepared for the next time.
    func unload() {
        isWanted = false
        loaded = nil
        // Until then it is still needed if the user comes back, and could not be loaded again.
        if loading == nil { standIn = nil }
    }

    private func startStandIn() -> Task<Model, any Error> {
        if let standIn { return standIn }
        let task = Task { [loadStandIn] in try await loadStandIn() }
        standIn = task
        return task
    }

    private func start() -> Task<Model, any Error> {
        if let loading { return loading }
        // First, because Core ML loads one model at a time: behind the other one, the stand-in would wait just as long.
        let standIn = startStandIn()
        let task = Task { [load] in
            _ = await standIn.result
            do {
                let model = try await load()
                self.ended(with: model)
                return model
            } catch {
                self.ended(with: nil)
                throw error
            }
        }
        loading = task
        useStandInFrom = nil
        return task
    }

    private func ended(with model: Model?) {
        loading = nil
        if isWanted { loaded = model }
        // When the model failed, the stand-in stays.
        if !isWanted || model != nil { standIn = nil }
    }

    private static func ends(_ task: Task<Model, any Error>, until end: ContinuousClock.Instant) async -> Bool {
        let (answers, answer) = AsyncStream<Bool>.makeStream()
        let wait = Task {
            _ = await task.result
            answer.yield(true)
        }
        let limit = Task {
            try? await Task.sleep(until: end, clock: .continuous)
            answer.yield(false)
        }
        defer { wait.cancel(); limit.cancel() }
        return await answers.first { _ in true } ?? false
    }
}
