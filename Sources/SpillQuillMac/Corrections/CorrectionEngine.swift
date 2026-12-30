import Foundation
import ParakeetCore
import SpillQuillCore

extension ModelSource {
    /// SpillCheck 0.8B, our own model, compressed to 4 bits for Core AI.
    static let spillCheck = ModelSource(
        // The address names a commit, so that the files behind it never change.
        folder: URL(string: "https://huggingface.co/joanfabregat/spillcheck-0.8b/resolve/9eb00b7c0f9dbcc5b5ab9fa4d2778de08f8893de/coreai")!,
        files: [
            .init(
                path: "SpillCheck-0.8B.aimodel/main.mlirb", size: 475_771_697,
                sha256: "2dd5b9e86b146aa62d25a180d2367df4b1e504c6d38ce15571ddeaef7c049244"
            ),
            .init(
                path: "SpillCheck-0.8B.aimodel/main.hash", size: 32,
                sha256: "86732a85c22578acfdf8ea8208b0dee47582daf70c1cd82dc91d94c1f94a8b61"
            ),
            .init(
                path: "SpillCheck-0.8B.aimodel/metadata.json", size: 105,
                sha256: "b1dacff02941a7b1503f6e767e5c4d1a10d763b85937eb3fac0e4c3827fb727b"
            ),
            .init(
                path: "tokenizer.json", size: 19_989_339,
                sha256: "a5cd9732badce41de57e6efce8302930ded1c1188c5f81feb2bd6c24c4a1941f"
            ),
        ]
    )
}

/// Downloads SpillCheck, and corrects text with it on this Mac. Nothing is sent anywhere.
@available(macOS 27.2, *)
struct CorrectionEngine: LocalModel, TextCompleting {
    private let store: ModelStore
    private let model: SpillCheck

    /// - Parameter directory: where all models are.
    init(directory: URL, source: ModelSource = .spillCheck, fetch: @escaping ModelStore.Fetch = ModelStore.online) {
        let folder = directory.appending(path: "spillcheck", directoryHint: .isDirectory)
        store = ModelStore(folder: folder, source: source, fetch: fetch)
        model = SpillCheck(
            model: folder.appending(path: "SpillCheck-0.8B.aimodel", directoryHint: .isDirectory),
            tokenizer: folder.appending(path: "tokenizer.json")
        )
    }

    var isDownloaded: Bool { store.isComplete }

    /// Downloads what is missing, then lets macOS fit the model to this Mac.
    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try store.createFolder()
        try await store.download(progress: progress)
        try Task.checkCancellation()
        try await model.prepare()
    }

    /// Loads the model into memory, so that the first dictation does not wait for it.
    func prepare() async { try? await model.prepare() }

    /// Gives the memory back.
    func unload() async { await model.unload() }

    func delete() async throws {
        // What macOS made of the model goes first, because it is found through the model.
        try? await model.deleteCache()
        try store.delete()
    }

    func complete(_ prompt: String) async throws -> String { try await model.complete(prompt) }
}
