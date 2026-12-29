import Foundation

/// Runs the Parakeet speech model on this device, mostly on the Neural Engine. Nothing is sent anywhere.
public actor ParakeetRunner {
    public enum Failure: Error, Sendable {
        /// The model is missing or could not be used.
        case model
    }

    /// Everything that was downloaded. Deleting this folder removes Parakeet completely.
    public nonisolated let folder: URL
    private let store: ModelStore
    private let model: Loader<CoreMLModel>
    private let style = ChosenStyle { try await WritingParts(folder: $0) }
    private let fetch: ModelStore.Fetch

    public init(directory: URL, source: ModelSource) {
        self.init(directory: directory, source: source, fetch: ModelStore.online)
    }

    init(directory: URL, source: ModelSource, fetch: @escaping ModelStore.Fetch) {
        self.fetch = fetch
        folder = directory.appending(path: "parakeet-ultra-long", directoryHint: .isDirectory)
        store = ModelStore(folder: folder, source: source, fetch: fetch)
        model = Loader { [folder] in
            try await CoreMLModel(folder: folder, on: .neuralEngine)
        } standIn: { [folder] in
            try await CoreMLModel(folder: folder, on: .processor)
        }
    }

    public nonisolated var isDownloaded: Bool { store.isComplete }

    /// Downloads what is missing, then prepares the model for this device, which takes a while the first time.
    /// `progress` goes from 0 to 1, and is 1 while the model is being prepared.
    public func download(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Downloaded again when needed, so not worth a place in the user's backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = folder
        try? excluded.setResourceValues(values)
        try await store.download(progress: progress)
        try Task.checkCancellation()
        _ = try await model.best()
    }

    /// Loads the model into memory, so that the first dictation does not wait for it.
    public func prepare() async {
        _ = try? await model.soonest()
        await style.prepare()
    }

    /// Gives the memory back. A transcription that is still running keeps its model until it ends.
    public func unload() async {
        await style.unload()
        await model.unload()
    }

    /// Deletes the model, and the styles with it.
    public func delete() async throws {
        await use(style: nil)
        await unload()
        try store.delete()
    }

    // MARK: - Styles

    /// Inside the model's folder, because a style is of no use without the model.
    public nonisolated func folder(of style: WritingStyle) -> URL {
        folder.appending(path: "styles/\(style.name)", directoryHint: .isDirectory)
    }

    public nonisolated func isDownloaded(_ style: WritingStyle) -> Bool { store(of: style).isComplete }

    /// Downloads what is missing of a style. The model itself has to be there already.
    public func download(_ style: WritingStyle, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard isDownloaded else { throw Failure.model }
        // The model may be deleted meanwhile, which has to delete its styles too.
        defer { if !isDownloaded { try? store(of: style).delete() } }
        try await store(of: style).download(progress: progress)
        guard isDownloaded else { throw Failure.model }
    }

    /// Deletes a style. If it was in use, the model writes in its own again.
    public func delete(_ style: WritingStyle) async throws {
        if await self.style.folder == folder(of: style) { await use(style: nil) }
        try store(of: style).delete()
    }

    /// Writes in another style from the next recording on, or in the model's own with nil. The folder is that of a
    /// `WritingStyle`, and holds Decoder.mlmodelc and JointDecisionv3.mlmodelc. The next recording loads them, or
    /// `prepare` before that.
    public func use(style folder: URL?) async { await style.use(folder) }

    /// Whether the chosen style is missing or broken, so that the last recording was written in the model's own.
    public var styleFailed: Bool { get async { await style.failed } }

    /// Called each time `styleFailed` changes.
    func onStyleProblem(_ call: @escaping @Sendable () -> Void) async { await style.watch(call) }

    private nonisolated func store(of style: WritingStyle) -> ModelStore {
        ModelStore(folder: folder(of: style), source: style.source, fetch: fetch)
    }

    // MARK: - Transcribing

    /// The text in a recording, empty when there is none. The model finds out the language by itself.
    public func transcribe(fileAt url: URL, keywords: [String] = []) async throws -> String {
        try Task.checkCancellation()
        guard isDownloaded else { throw Failure.model }
        let model = try await model.soonest()
        return try await style.text { parts in
            var model = model
            if let parts { model.parts = parts }
            return try await Self.text(in: url, keywords: keywords, model: model)
        }
    }

    /// Outside the actor, so that it can be asked other things meanwhile.
    @concurrent private nonisolated static func text(in url: URL, keywords: [String], model: CoreMLModel) async throws -> String {
        try await Recognizer(model: model).text(of: try Audio.samples(of: url), keywords: keywords)
    }
}
