import Foundation
import Observation
import ParakeetKit

/// Parakeet on this iPhone or iPad: downloaded on request, used for dictation in the app only, and removed again to
/// reclaim the space. The keyboard keeps the online engine: iOS gives keyboards too little memory for the model.
@MainActor
@Observable
final class Parakeet {
    enum Status: Equatable {
        case off, ready
        /// From 0 to 1.
        case downloading(Double)
        /// iOS is fitting the model to this device.
        case preparing
        case failed(String)
    }

    /// About what is downloaded, in bytes. The same model as on the Mac.
    static let size: Int64 = 615_000_000
    /// In the app group, so that the keyboard can say why it still needs an online engine.
    static let usedKey = "parakeetInApp"

    private(set) var status: Status
    let transcriber: ParakeetTranscriber

    @ObservationIgnored private let runner: ParakeetRunner
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var download: Task<Void, Never>?

    init(defaults: UserDefaults) {
        // The app's own folder, not the app group: the keyboard has no use for it.
        let runner = ParakeetRunner(directory: URL.applicationSupportDirectory.appending(path: "Models", directoryHint: .isDirectory))
        self.runner = runner
        self.defaults = defaults
        transcriber = ParakeetTranscriber(runner: runner)
        status = runner.isDownloaded ? .ready : .off
        if status == .off { defaults.set(false, forKey: Self.usedKey) }
        if isUsed { Task { await runner.prepare() } }
    }

    /// Whether dictation in the app uses Parakeet instead of the online engine. On once it is downloaded.
    var isUsed: Bool {
        get {
            access(keyPath: \.isUsed)
            return status == .ready && defaults.bool(forKey: Self.usedKey)
        }
        set {
            withMutation(keyPath: \.isUsed) { defaults.set(newValue, forKey: Self.usedKey) }
            Task { [runner] in if newValue { await runner.prepare() } else { await runner.unload() } }
        }
    }

    var isWorking: Bool {
        switch status {
        case .downloading, .preparing: true
        case .off, .ready, .failed: false
        }
    }

    /// Room left on this device, so the download is not started without it.
    var freeSpace: Int64? {
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    func turnOn() {
        guard download == nil, status != .ready else { return }
        if let free = freeSpace, free < Self.size * 2 {
            status = .failed("There is not enough free space. Parakeet needs about \(Self.sizeText), and room to unpack it.")
            return
        }
        status = .downloading(0)
        let progress = Task { [weak self] in
            while !Task.isCancelled {
                await self?.updateProgress()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        download = Task { [runner] in
            var failure: String?
            do {
                try await runner.download()
            } catch {
                failure = error.localizedDescription
            }
            progress.cancel()
            defer { download = nil }
            if Task.isCancelled {
                try? await runner.delete()
                status = .off
            } else if let failure {
                try? await runner.delete()
                status = .failed("The download did not finish. \(failure)")
            } else {
                status = .ready
                isUsed = true
            }
        }
    }

    func cancel() { download?.cancel() }

    /// Deletes the model, which gives its space back.
    func remove() async {
        isUsed = false
        do {
            try await runner.delete()
            status = .off
        } catch {
            status = .failed("Parakeet could not be deleted. \(error.localizedDescription)")
        }
    }

    static var sizeText: String { size.formatted(.byteCount(style: .file)) }

    private func updateProgress() async {
        let folder = runner.folder
        let bytes = await Task.detached { Self.bytes(in: folder) }.value
        guard !Task.isCancelled, download != nil else { return }
        let fraction = Double(bytes) / Double(Self.size)
        status = fraction < 0.98 ? .downloading(fraction) : .preparing
    }

    private nonisolated static func bytes(in folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else {
            return 0
        }
        return files.reduce(0) { total, file in
            total + Int64((try? (file as? URL)?.resourceValues(forKeys: keys).totalFileAllocatedSize) ?? 0)
        }
    }
}

/// Parakeet as one of SpillQuill's transcribers.
struct ParakeetTranscriber: Transcribing {
    let runner: ParakeetRunner

    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        do {
            let language = options.languages.count == 1 ? options.languages[0] : nil
            var text = try await runner.transcribe(fileAt: url, keywords: options.keywords, language: language)
            if options.leavesOutFillers { text = Fillers.remove(from: text, languages: options.languages) }
            guard text.contains(where: { !$0.isWhitespace }) else { throw TranscriptionError.noSpeech }
            return text
        } catch ParakeetRunner.Failure.noSpeech {
            throw TranscriptionError.noSpeech
        } catch ParakeetRunner.Failure.model {
            throw TranscriptionError.modelProblem
        }
    }
}
