import Foundation
import ParakeetCore
import SpillQuillCore

/// Runs the Parakeet speech model on this Mac, mostly on the Neural Engine. Nothing is sent anywhere.
struct ParakeetEngine: Transcribing {
    private let runner: ParakeetRunner
    /// What earlier versions of the app downloaded. This engine cannot use it.
    private let oldFolder: URL

    init(directory: URL) {
        runner = ParakeetRunner(directory: directory, source: .ultra)
        oldFolder = directory.appending(path: "parakeet-ultra", directoryHint: .isDirectory)
    }

    /// Its models need the Neural Engine, which Intel Macs do not have.
    static var isSupported: Bool {
        #if arch(arm64)
        true
        #else
        false
        #endif
    }

    var isDownloaded: Bool { runner.isDownloaded }

    /// Downloads what is missing, then prepares the model for this Mac, which takes a while the first time.
    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try await runner.download(progress: progress)
        deleteOldModel()
    }

    /// Loads the model into memory, so that the first dictation does not wait for it.
    func prepare() async { await runner.prepare() }

    /// Gives the memory back.
    func unload() async { await runner.unload() }

    func delete() async throws {
        deleteOldModel()
        try await runner.delete()
    }

    /// About as large as the new one, so not worth keeping. It does no harm when this fails.
    private func deleteOldModel() { try? FileManager.default.removeItem(at: oldFolder) }

    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        var text: String
        do {
            text = try await runner.transcribe(fileAt: url, keywords: options.keywords)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw TranscriptionError.modelProblem
        }
        if options.leavesOutFillers { text = Fillers.remove(from: text, languages: options.languages) }
        guard text.contains(where: { !$0.isWhitespace }) else { throw TranscriptionError.noSpeech }
        return text
    }
}
