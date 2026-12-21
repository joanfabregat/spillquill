import FluidAudio
import Foundation

/// Runs the Parakeet speech model on this device, mostly on the Neural Engine. Nothing is sent anywhere.
/// The same model and steps as the Mac app's ParakeetEngine.
public actor ParakeetRunner {
    public enum Failure: Error, Sendable {
        /// Too short or silent.
        case noSpeech
        /// The model is missing or could not be used.
        case model
    }

    private static let version = AsrModelVersion.ultra
    private static let folderName = "parakeet-ultra"

    /// Everything that was downloaded. Deleting this folder removes Parakeet completely.
    public nonisolated let folder: URL
    private var loading: Task<AsrManager, any Error>?
    private var transcriptions = 0

    public init(directory: URL) {
        // The library insists on this name for the last part.
        folder = directory.appending(path: Self.folderName, directoryHint: .isDirectory)
    }

    public nonisolated var isDownloaded: Bool { AsrModels.modelsExist(at: folder, version: Self.version) }

    /// Downloads what is missing, then prepares the model, which takes a while the first time.
    public func download() async throws {
        let parent = folder.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        // Downloaded again when needed, so not worth a place in the user's backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = parent
        try? excluded.setResourceValues(values)
        _ = try await AsrModels.download(to: folder, version: Self.version)
        try Task.checkCancellation()
        _ = try await manager()
    }

    /// Loads the model into memory, so that the first dictation does not wait for it.
    public func prepare() async {
        _ = try? await manager()
    }

    /// Gives the memory back.
    public func unload() async {
        let unloaded = loading
        loading = nil
        guard let manager = try? await unloaded?.value else { return }
        // A transcription that is still running keeps its model, which goes away by itself afterwards.
        guard transcriptions == 0 else { return }
        await manager.cleanup()
    }

    public func delete() async throws {
        await unload()
        do {
            try FileManager.default.removeItem(at: folder)
        } catch CocoaError.fileNoSuchFile {}
    }

    /// The text in a WAV recording. `language` is a code such as "en", or nil to let the model tell.
    public func transcribe(fileAt url: URL, keywords: [String], language: String?) async throws -> String {
        try Task.checkCancellation()
        // Otherwise the library would start downloading again in the middle of a dictation.
        guard isDownloaded else { throw Failure.model }
        transcriptions += 1
        defer { transcriptions -= 1 }
        do {
            let manager = try await manager()
            await manager.setCustomVocabulary(keywords.map { CustomVocabularyTerm(text: $0) })
            var state = try TdtDecoderState(decoderLayers: Self.version.decoderLayers)
            return try await manager.transcribe(url, decoderState: &state, language: language.flatMap(Language.init)).text
        } catch let error as CancellationError {
            throw error
        } catch ASRError.invalidAudioData {
            // Shorter than the model can work with.
            throw Failure.noSpeech
        } catch {
            throw Failure.model
        }
    }

    private func manager() async throws -> AsrManager {
        if let loading { return try await loading.value }
        let task = Task { [folder] in
            let manager = AsrManager(config: .default)
            try await manager.loadModels(try await AsrModels.load(from: folder, version: Self.version))
            return manager
        }
        loading = task
        do {
            return try await task.value
        } catch {
            if loading == task { loading = nil }
            throw error
        }
    }
}
