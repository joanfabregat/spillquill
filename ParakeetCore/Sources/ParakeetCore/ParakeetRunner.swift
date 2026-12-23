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
    private var style: URL?
    /// Those of the style, once loaded.
    private var parts: WritingParts?

    public init(directory: URL, source: ModelSource) {
        folder = directory.appending(path: "parakeet-ultra-long", directoryHint: .isDirectory)
        store = ModelStore(folder: folder, source: source)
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
        _ = try? await styleParts()
    }

    /// Gives the memory back. A transcription that is still running keeps its model until it ends.
    public func unload() async {
        parts = nil
        await model.unload()
    }

    public func delete() async throws {
        await unload()
        try store.delete()
    }

    /// Writes in another style from the next recording on, or in the model's own with nil. The folder holds the style's
    /// Decoder.mlmodelc and JointDecisionv3.mlmodelc. The next recording loads them, or `prepare` before that.
    public func use(style folder: URL?) {
        guard folder != style else { return }
        (style, parts) = (folder, nil)
    }

    /// The text in a recording, empty when there is none. The model finds out the language by itself.
    public func transcribe(fileAt url: URL, keywords: [String] = []) async throws -> String {
        try Task.checkCancellation()
        guard isDownloaded else { throw Failure.model }
        var model = try await model.soonest()
        if let parts = try await styleParts() { model.parts = parts }
        return try await Self.text(in: url, keywords: keywords, model: model)
    }

    private func styleParts() async throws -> WritingParts? {
        guard let style else { return nil }
        if let parts { return parts }
        let loaded = try await WritingParts(folder: style)
        // Another style may have been chosen meanwhile.
        if self.style == style { parts = loaded }
        return loaded
    }

    /// Outside the actor, so that it can be asked other things meanwhile.
    @concurrent private nonisolated static func text(in url: URL, keywords: [String], model: CoreMLModel) async throws -> String {
        try await Recognizer(model: model).text(of: try Audio.samples(of: url), keywords: keywords)
    }
}
