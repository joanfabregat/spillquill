import AppKit
import Foundation
import SpillQuillCore
@testable import SpillQuillMac

struct FakeError: LocalizedError {
    var errorDescription: String? { "It went wrong." }
}

/// What happened, in order, across all the fakes of one test.
@MainActor
final class EventLog {
    var events: [String] = []
}

@MainActor
final class FakeMicrophone: MicrophoneAccess {
    var status = MicrophoneStatus.allowed
    var requests = 0
    private var answer: CheckedContinuation<Bool, Never>?

    func request() async -> Bool {
        requests += 1
        return await withCheckedContinuation { answer = $0 }
    }

    var isAsking: Bool { answer != nil }

    func reply(_ allowed: Bool) {
        status = allowed ? .allowed : .denied
        answer?.resume(returning: allowed)
        answer = nil
    }
}

@MainActor
final class FakeMicrophones: MicrophoneListing {
    static let desk = Microphone(id: "desk", name: "Desk Microphone")
    static let headset = Microphone(id: "headset", name: "Headset")

    var connected = [desk, headset]
    var systemDefault: Microphone? = desk
    var builtIn: Microphone?
    var bluetooth: Set<String> = []

    func isBluetooth(_ microphone: Microphone) -> Bool { bluetooth.contains(microphone.id) }
}

final class FakeLevel: MicrophoneLevel {
    var averagePower: Float = -15
    var isStopped = false

    func stop() { isStopped = true }
}

@MainActor
final class FakeRecorder: AudioRecording {
    var onUnexpectedStop: (@MainActor () -> Void)?
    var length: TimeInterval = 2
    var level = 0.5
    var startError: (any Error)?
    var isRecording = false
    var starts = 0

    func start(writingTo url: URL) throws {
        if let startError { throw startError }
        starts += 1
        isRecording = true
    }

    func stop() -> TimeInterval {
        isRecording = false
        return length
    }
}

@MainActor
final class FakeRecordings: RecordingLibrary {
    var pending: [Recording] = []
    var created: [Recording] = []
    var discarded: [Recording] = []

    func makeRecording(_ format: RecordingFormat) throws -> Recording {
        let recording = Recording(url: URL(filePath: "/dev/null"))
        created.append(recording)
        return recording
    }

    func keepForRetry(_ recording: Recording) {
        if !pending.contains(recording) { pending.insert(recording, at: 0) }
    }

    func discard(_ recording: Recording) {
        pending.removeAll { $0 == recording }
        discarded.append(recording)
    }

    func discardExpired() { pending.forEach(discard) }
}

/// Follows the contract of `DictationProcessor`: keeps the audio on failure, deletes it on success.
@MainActor
final class FakeProcessor: RecordingProcessing {
    var processed: [Recording] = []
    private let recordings: FakeRecordings
    private let log: EventLog
    private var waiting: CheckedContinuation<Transcript, any Error>?

    init(recordings: FakeRecordings, log: EventLog) {
        self.recordings = recordings
        self.log = log
    }

    /// Whether it corrects texts, which then takes until `finishCorrection` or `skipCorrection`.
    var corrects = false
    private var correction: CheckedContinuation<String?, Never>?

    func process(_ recording: Recording, onCorrecting: @MainActor () -> Void) async throws -> Transcript {
        processed.append(recording)
        do {
            let transcript = try await withCheckedThrowingContinuation { waiting = $0 }
            recordings.discard(recording)
            log.events.append("saved")
            guard corrects else { return transcript }
            onCorrecting()
            guard let text = await withCheckedContinuation({ correction = $0 }) else { return transcript }
            return Transcript(id: transcript.id, text: text, original: transcript.text)
        } catch {
            recordings.keepForRetry(recording)
            throw error
        }
    }

    var isWaiting: Bool { waiting != nil }

    func skipCorrection() { finishCorrection(nil) }

    func finishCorrection(_ text: String?) {
        correction?.resume(returning: text)
        correction = nil
    }

    func finish(_ result: Result<String, any Error>) {
        finish(transcript: result.map { Transcript(text: $0) })
    }

    func finish(transcript result: Result<Transcript, any Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }
}

@MainActor
final class FakeOutput: TextOutput {
    var outcome = PasteOutcome.pasted
    var pasted: [String] = []
    var copied: [String] = []
    private let log: EventLog

    init(log: EventLog) { self.log = log }

    func paste(_ text: String) async -> PasteOutcome {
        pasted.append(text)
        log.events.append("pasted")
        return outcome
    }

    func copy(_ text: String) { copied.append(text) }
}

@MainActor
final class FakeCancelKey: CancelKey {
    var action: (@MainActor () -> Void)?
    var isArmed: Bool { action != nil }

    func arm(_ action: @escaping @MainActor @Sendable () -> Void) { self.action = action }
    func disarm() { action = nil }
}

@MainActor
final class FakeHotKeys: HotKeyRegistering {
    var registered: [UInt32: Shortcut] = [:]
    var refused: [Shortcut] = []
    var isAccessibilityAllowed = true
    private var handlers: [UInt32: HotKeyHandlers] = [:]
    private var nextID: UInt32 = 1

    func register(_ shortcut: Shortcut, handlers: HotKeyHandlers) throws -> UInt32 {
        if shortcut == .globe, !isAccessibilityAllowed { throw ShortcutError.needsAccessibility }
        if refused.contains(shortcut) || registered.values.contains(shortcut) { throw ShortcutError.unavailable }
        defer { nextID += 1 }
        registered[nextID] = shortcut
        self.handlers[nextID] = handlers
        return nextID
    }

    func unregister(_ id: UInt32) {
        registered[id] = nil
        handlers[id] = nil
    }

    func press(_ shortcut: Shortcut) {
        guard let id = registered.first(where: { $0.value == shortcut })?.key else { return }
        handlers[id]?.press()
    }
}

@MainActor
final class FakeScheduler: Scheduling {
    private(set) var now = Duration.zero
    private var timers: [Int: (time: Duration, action: @MainActor () -> Void)] = [:]
    private var nextID = 0

    func after(_ delay: Duration, _ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        nextID += 1
        let id = nextID
        timers[id] = (now + delay, action)
        return { self.timers[id] = nil }
    }

    func wait(milliseconds: Int) {
        let end = now + .milliseconds(milliseconds)
        while let next = timers.filter({ $0.value.time <= end }).min(by: { $0.value.time < $1.value.time }) {
            timers[next.key] = nil
            now = next.value.time
            next.value.action()
        }
        now = end
    }
}

#if FullEdition
@MainActor
final class FakeKeyboard: PasteKeyboard {
    var isAllowed = true
    var canSend = true
    var typed: [String] = []
    var onSend: () -> Void = {}

    func waitForModifierRelease() async {}

    func sendPaste() -> Bool {
        if canSend { onSend() }
        return canSend
    }

    func type(_ text: TypeableText) async -> Bool {
        if canSend { typed.append(text.pieces.joined()) }
        return canSend
    }
}
#endif

@MainActor
final class FakeUpdateInstaller: UpdateInstalling {
    var onResult: (@MainActor (UpdateResult) -> Void)?
    var isBusy = false
    /// For each time it looked, whether that included skipped versions.
    var checks: [Bool] = []
    /// How many times it looked and downloaded by itself.
    var downloads = 0
    var installs = 0

    func check(includingSkipped: Bool) { checks.append(includingSkipped) }
    func checkAndDownload() { downloads += 1 }
    func install() { installs += 1 }
    func finish(_ result: UpdateResult) { onResult?(result) }
}

/// Lets other main actor work run until the condition holds. Returns false after about five seconds.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<1000 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

/// Settings in a temporary folder. A named suite would leave an empty file in ~/Library/Preferences.
final class TemporaryDefaults {
    let defaults: UserDefaults
    private let directory = TemporaryDirectory()
    private let name: String

    init() {
        try? FileManager.default.createDirectory(at: directory.url, withIntermediateDirectories: true)
        name = directory.url.appending(path: "settings").path
        defaults = UserDefaults(suiteName: name)!
    }

    deinit { defaults.removePersistentDomain(forName: name) }
}

/// A folder that is deleted after the test.
final class TemporaryDirectory {
    let url = FileManager.default.temporaryDirectory.appending(path: "SpillQuillMacTests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: url) }
}
