import Foundation
import Observation
import ParakeetCore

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
    static let size = ModelSource.ultra.size
    /// In the app group, so that the keyboard can say why it still needs an online engine.
    static let usedKey = "parakeetInApp"

    private(set) var status: Status
    let transcriber: ParakeetTranscriber
    let styles: StyleChoice

    @ObservationIgnored private let runner: ParakeetRunner
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var download: Task<Void, Never>?

    init(defaults: UserDefaults) {
        // The app's own folder, not the app group: the keyboard has no use for it.
        let directory = URL.applicationSupportDirectory.appending(path: "Models", directoryHint: .isDirectory)
        let runner = ParakeetRunner(directory: directory, source: .ultra)
        self.runner = runner
        self.defaults = defaults
        transcriber = ParakeetTranscriber(runner: runner)
        styles = StyleChoice(runner: runner, defaults: defaults)
        status = runner.isDownloaded ? .ready : .off
        if status == .off { defaults.set(false, forKey: Self.usedKey) }
        if isUsed { Task { await runner.prepare() } }
        // What earlier versions of the app downloaded. This engine cannot use it, and it is as large as the new one.
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: directory.appending(path: "parakeet-ultra")) }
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
        download = Task { [runner] in
            var failure: String?
            do {
                try await runner.download { fraction in
                    Task { @MainActor in self.downloaded(fraction) }
                }
            } catch {
                failure = error.localizedDescription
            }
            defer { download = nil }
            if Task.isCancelled {
                try? await runner.delete()
                styles.reset()
                status = .off
            } else if let failure {
                // What has arrived stays, so that another try goes on from there.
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
        styles.reset()
    }

    static var sizeText: String { size.formatted(.byteCount(style: .file)) }

    /// Each step arrives on its own, so an older one may come last.
    private func downloaded(_ fraction: Double) {
        guard case .downloading(let before) = status, fraction > before else { return }
        status = fraction < 1 ? .downloading(fraction) : .preparing
    }
}

/// Parakeet as one of SpillQuill's transcribers.
struct ParakeetTranscriber: Transcribing {
    let runner: ParakeetRunner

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
