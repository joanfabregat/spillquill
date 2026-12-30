import Foundation
import SpillQuillCore

enum MicrophoneStatus {
    case allowed, undecided, denied
}

@MainActor
protocol MicrophoneAccess {
    var status: MicrophoneStatus { get }
    /// Shows the system question. Returns whether the user allowed the microphone.
    func request() async -> Bool
}

@MainActor
protocol AudioRecording: AnyObject {
    /// Called when recording ended without `stop()`. Call `stop()` afterwards to get the usable length.
    var onUnexpectedStop: (@MainActor () -> Void)? { get set }
    /// How loud the microphone is right now, from 0 to 1.
    var level: Double { get }
    func start(writingTo url: URL) throws
    /// Closes the file before returning. Returns the recorded length in seconds.
    func stop() -> TimeInterval
}

@MainActor
protocol RecordingLibrary: AnyObject {
    var pending: [Recording] { get }
    func makeRecording(_ format: RecordingFormat) throws -> Recording
    func keepForRetry(_ recording: Recording)
    func discard(_ recording: Recording)
    func discardExpired()
}

@MainActor
protocol RecordingProcessing {
    /// `onCorrecting` is called once the transcript is saved, if it is going to be corrected.
    func process(_ recording: Recording, onCorrecting: @MainActor () -> Void) async throws -> Transcript
    /// Makes `process` return at once with the text as it was transcribed.
    func skipCorrection()
}

enum PasteOutcome {
    case pasted
    /// The text was left on the clipboard because this edition never pastes.
    case copied
    /// The text was left on the clipboard because macOS does not let the app paste.
    case needsAccessibility
    /// The text was left on the clipboard because the paste could not be sent.
    case failed
}

@MainActor
protocol TextOutput: AnyObject {
    func paste(_ text: String) async -> PasteOutcome
    func copy(_ text: String)
    /// For quitting, when there is no time left to wait.
    func restoreNow()
}

extension TextOutput {
    func restoreNow() {}
}

/// The Escape key, taken over only while a dictation is going on.
@MainActor
protocol CancelKey: AnyObject {
    func arm(_ action: @escaping @MainActor @Sendable () -> Void)
    func disarm()
}

extension RecordingStore: RecordingLibrary {}
extension DictationProcessor: RecordingProcessing {}
