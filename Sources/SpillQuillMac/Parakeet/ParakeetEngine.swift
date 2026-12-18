import FluidAudio
import Foundation
import SpillQuillCore

/// Runs the Parakeet speech model on this Mac, mostly on the Neural Engine. Nothing is sent anywhere.
actor ParakeetEngine: Transcribing {
    private static let version = AsrModelVersion.ultra
    private static let folderName = "parakeet-ultra"

    /// Everything that was downloaded. Deleting this folder removes Parakeet completely.
    nonisolated let folder: URL
    private var loading: Task<AsrManager, any Error>?
    private var transcriptions = 0

    init(directory: URL) {
        // The library insists on this name for the last part.
        folder = directory.appending(path: Self.folderName, directoryHint: .isDirectory)
    }

    /// Its models need the Neural Engine, which Intel Macs do not have.
    static var isSupported: Bool {
        #if arch(arm64)
        true
        #else
        false
        #endif
    }

    nonisolated var isDownloaded: Bool { AsrModels.modelsExist(at: folder, version: Self.version) }

    /// Downloads what is missing, then prepares the model for this Mac, which takes a while the first time.
    func download() async throws {
        let parent = folder.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = parent
        try? excluded.setResourceValues(values)
        _ = try await AsrModels.download(to: folder, version: Self.version)
        try Task.checkCancellation()
        _ = try await manager()
    }

    /// Loads the model into memory, so that the first dictation does not wait for it.
    func prepare() async {
        _ = try? await manager()
    }

    /// Gives the memory back.
    func unload() async {
        // First, so that whoever needs the model from now on loads it again instead of getting an empty one.
        let unloaded = loading
        loading = nil
        guard let manager = try? await unloaded?.value else { return }
        // A transcription that is still running keeps its model, which goes away by itself afterwards.
        guard transcriptions == 0 else { return }
        await manager.cleanup()
    }

    func delete() async throws {
        await unload()
        do {
            try FileManager.default.removeItem(at: folder)
        } catch CocoaError.fileNoSuchFile {}
    }

    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        try Task.checkCancellation()
        // Otherwise the library would start downloading again in the middle of a dictation.
        guard isDownloaded else { throw TranscriptionError.modelProblem }
        transcriptions += 1
        defer { transcriptions -= 1 }
        do {
            let manager = try await manager()
            await manager.setCustomVocabulary(options.keywords.map { CustomVocabularyTerm(text: $0) })
            var state = try TdtDecoderState(decoderLayers: Self.version.decoderLayers)
            let language = options.languages.count == 1 ? Language(rawValue: options.languages[0]) : nil
            var text = try await manager.transcribe(url, decoderState: &state, language: language).text
            if options.leavesOutFillers { text = Fillers.remove(from: text, languages: options.languages) }
            guard text.contains(where: { !$0.isWhitespace }) else { throw TranscriptionError.noSpeech }
            return text
        } catch let error as TranscriptionError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch ASRError.invalidAudioData {
            // Shorter than the model can work with.
            throw TranscriptionError.noSpeech
        } catch {
            throw TranscriptionError.modelProblem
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
            // Try again next time, unless another attempt has started already.
            if loading == task { loading = nil }
            throw error
        }
    }
}
