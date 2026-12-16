import AppKit
import Foundation
import YapparrotCore
@testable import YapparrotMac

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
final class FakeRecorder: AudioRecording {
    var onUnexpectedStop: (@MainActor () -> Void)?
    var length: TimeInterval = 2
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

    func makeRecording() throws -> Recording {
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
}

/// Follows the contract of `DictationProcessor`: keeps the audio on failure, deletes it on success.
@MainActor
final class FakeProcessor: RecordingProcessing {
    var processed: [Recording] = []
    private let recordings: FakeRecordings
    private let log: EventLog
    private var waiting: CheckedContinuation<String, any Error>?

    init(recordings: FakeRecordings, log: EventLog) {
        self.recordings = recordings
        self.log = log
    }

    func process(_ recording: Recording) async throws -> Transcript {
        processed.append(recording)
        do {
            let text = try await withCheckedThrowingContinuation { waiting = $0 }
            recordings.discard(recording)
            log.events.append("saved")
            return Transcript(text: text)
        } catch {
            recordings.keepForRetry(recording)
            throw error
        }
    }

    var isWaiting: Bool { waiting != nil }

    func finish(_ result: Result<String, any Error>) {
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

    func arm(_ action: @escaping @MainActor () -> Void) { self.action = action }
    func disarm() { action = nil }
}

@MainActor
final class FakeHotKeys: HotKeyRegistering {
    var registered: [UInt32: Shortcut] = [:]
    var refused: [Shortcut] = []
    private var actions: [UInt32: @MainActor () -> Void] = [:]
    private var nextID: UInt32 = 1

    func register(_ shortcut: Shortcut, action: @escaping @MainActor () -> Void) throws -> UInt32 {
        if refused.contains(shortcut) || registered.values.contains(shortcut) { throw ShortcutError.unavailable }
        defer { nextID += 1 }
        registered[nextID] = shortcut
        actions[nextID] = action
        return nextID
    }

    func unregister(_ id: UInt32) {
        registered[id] = nil
        actions[id] = nil
    }

    func press(_ shortcut: Shortcut) {
        guard let id = registered.first(where: { $0.value == shortcut })?.key else { return }
        actions[id]?()
    }
}

@MainActor
final class FakeKeyboard: PasteKeyboard {
    var isAllowed = true
    var canSend = true
    var onSend: () -> Void = {}

    func waitForModifierRelease() async {}

    func sendPaste() -> Bool {
        if canSend { onSend() }
        return canSend
    }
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

/// Settings storage that is thrown away after the test.
final class TemporaryDefaults {
    let name = "YapparrotMacTests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: name)! }
    deinit { defaults.removePersistentDomain(forName: name) }
}

/// A folder that is deleted after the test.
final class TemporaryDirectory {
    let url = FileManager.default.temporaryDirectory.appending(path: "YapparrotMacTests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: url) }
}
