import Foundation
import SpillQuillCore

/// Runs one dictation at a time: idle, recording, transcribing, correcting if that is on, then idle again.
@MainActor
final class DictationController {
    enum State {
        case idle, askingPermission, recording, transcribing
        /// The transcript is saved, and a language model is improving it.
        case correcting
    }

    /// Where the text of a dictation goes.
    enum Destination: Equatable {
        /// Pasted where the cursor is, in any app. What the shortcut does.
        case cursor
        /// Only into the history, from the record button of the window.
        case window
        /// Added to the end of an earlier transcript, from its Add More button.
        case appending(Transcript.ID)
    }

    struct Services {
        /// What the chosen vendor reads. Nil while none is set up.
        var recordingFormat: @MainActor () -> RecordingFormat?
        var microphone: any MicrophoneAccess
        var recorder: any AudioRecording
        var recordings: any RecordingLibrary
        var processor: any RecordingProcessing
        var output: any TextOutput
        var cancelKey: any CancelKey
        var beep: @MainActor () -> Void
        /// The vendor the user chose. Nil while none is set up.
        var vendor: @MainActor () -> Vendor? = { nil }
        /// Whether Parakeet transcribes the next dictation because there is no connection.
        var isOffline: @MainActor () -> Bool = { false }
        /// Adds the text of the first transcript to the second one, and forgets the first.
        var append: @MainActor (Transcript.ID, Transcript.ID) throws -> Void = { _, _ in }
    }

    /// Too short for even a quick "yes".
    static let minimumLength: TimeInterval = 0.3
    /// Anything shorter than this in which nobody spoke was an accidental press, and is forgotten without a word.
    static let minimumSilence: TimeInterval = 5

    /// How long the vendor that stood in for the chosen one is named after a dictation.
    static let standInLength = Duration.seconds(2)

    private(set) var state = State.idle {
        didSet {
            if state == .idle {
                startedOffline = false
                destination = .cursor
                recordingStartedAt = nil
            }
            onChange?()
        }
    }
    /// Where the current dictation goes. Back to the cursor once it is done.
    private(set) var destination = Destination.cursor
    /// When the current recording started, for the timer in the window.
    private(set) var recordingStartedAt: Date?
    /// The recording started without a connection, so Parakeet transcribes it.
    private(set) var startedOffline = false
    /// The vendor that transcribed the last dictation in place of the chosen one, for a moment.
    private(set) var standIn: Vendor? { didSet { onChange?() } }
    private(set) var problem: Problem? { didSet { onChange?() } }
    /// Good news that has no other visible effect, such as a retry that worked.
    private(set) var notice: String? { didSet { onChange?() } }

    var onChange: (@MainActor () -> Void)?
    /// Called for problems that the user can fix somewhere.
    var onActionableProblem: (@MainActor (Problem) -> Void)?

    private let services: Services
    private let maximumLength: Duration
    private let standInLength: Duration
    private var standInTimer: Task<Void, Never>?
    private var startsAfterPermission = false
    /// Where the next recording goes, kept while macOS asks about the microphone.
    private var requestedDestination = Destination.cursor
    private var recording: Recording?
    private var lengthLimit: Task<Void, Never>?
    /// Nil once the transcript is saved, because then there is nothing left to cancel.
    private var transcription: Task<Void, Never>?

    init(
        services: Services, maximumLength: Duration = .seconds(60 * 60),
        standInLength: Duration = DictationController.standInLength
    ) {
        self.services = services
        self.maximumLength = maximumLength
        self.standInLength = standInLength
        services.recorder.onUnexpectedStop = { [weak self] in self?.recorderStoppedByItself() }
    }

    var inputLevel: Double { state == .recording ? services.recorder.level : 0 }

    // MARK: - User actions

    func start() {
        switch state {
        case .idle:
            requestedDestination = .cursor
            beginIfPossible()
        case .transcribing, .correcting: services.beep()
        case .askingPermission, .recording: break
        }
    }

    func stop() {
        switch state {
        case .recording: finishRecording(stoppedEarly: false)
        // The key was released while the system question was still open.
        case .askingPermission: startsAfterPermission = false
        case .idle, .transcribing, .correcting: break
        }
    }

    /// The Start/Stop menu item, and the record buttons of the window.
    func toggle(into destination: Destination = .cursor) {
        switch state {
        case .idle:
            requestedDestination = destination
            beginIfPossible()
        case .askingPermission:
            // A second press means "stop", so answering the system question must not start a recording.
            startsAfterPermission.toggle()
        case .recording:
            finishRecording(stoppedEarly: false)
        case .transcribing, .correcting:
            services.beep()
        }
    }

    /// Forgets the recording. Does nothing while transcribing, because the shortcut calls this after a short press.
    func cancel() {
        // Otherwise allowing the microphone would start a recording that nobody is waiting for.
        if state == .askingPermission { startsAfterPermission = false }
        guard state == .recording, let recording else { return }
        _ = stopRecorder()
        services.recordings.discard(recording)
        state = .idle
    }

    /// Stops waiting for the transcript, and keeps the audio for a retry.
    func cancelTranscription() {
        guard state == .transcribing, let transcription, let recording else { return }
        transcription.cancel()
        endTranscription()
        // The processor does this too, but Parakeet may not notice the cancellation before it is done.
        services.recordings.keepForRetry(recording)
        state = .idle
    }

    /// Stops waiting for the correction, and goes on with the text as it was transcribed.
    func useOriginal() {
        guard state == .correcting else { return }
        services.processor.skipCorrection()
    }

    /// Retries a failed recording. The result is copied, not pasted: the cursor has moved on since.
    func retry(_ recording: Recording) {
        guard state == .idle else { return services.beep() }
        guard services.recordings.pending.contains(recording), checkVendor() else { return }
        problem = nil
        notice = nil
        transcribe(recording) { [services] transcript in
            services.output.copy(transcript.text)
            self.notice = "The retried transcript is on the clipboard."
        }
    }

    func discardFailedRecording(_ recording: Recording) {
        guard state == .idle else { return services.beep() }
        services.recordings.discard(recording)
        problem = nil
    }

    /// Forgets failed recordings that nobody retried for an hour.
    func discardExpiredRecordings() {
        // One of them may be the recording that is being retried.
        guard state != .transcribing, state != .correcting else { return }
        let before = services.recordings.pending.count
        services.recordings.discardExpired()
        if services.recordings.pending.count != before { onChange?() }
    }

    func dismissNotice() {
        if notice != nil { notice = nil }
    }

    func clearProblem(fixedBy remedy: Problem.Remedy) {
        if problem?.remedy == remedy { problem = nil }
    }

    func report(_ newProblem: Problem) {
        problem = newProblem
        if newProblem.remedy != nil {
            onActionableProblem?(newProblem)
        } else {
            services.beep()
        }
    }

    // MARK: - System events

    /// Synchronous, because the app is about to exit.
    func prepareToQuit() {
        startsAfterPermission = false
        switch state {
        // While correcting, the transcript is in the history already.
        case .idle, .askingPermission, .correcting: break
        case .recording: _ = keepRecordingForLater()
        case .transcribing:
            if let recording { services.recordings.keepForRetry(recording) }
        }
    }

    /// Otherwise the microphone could still be on when the Mac wakes up, with nobody expecting it.
    func macWillSleep() {
        guard state == .recording else { return }
        if keepRecordingForLater() { report(.macWentToSleep) }
    }

    // MARK: - Recording

    private func checkVendor() -> Bool {
        if services.recordingFormat() != nil { return true }
        report(.missingKey)
        return false
    }

    private func beginIfPossible() {
        guard checkVendor() else { return }
        switch services.microphone.status {
        case .allowed:
            beginRecording()
        case .denied:
            report(.microphoneDenied)
        case .undecided:
            state = .askingPermission
            startsAfterPermission = true
            Task {
                let allowed = await services.microphone.request()
                state = .idle
                if !allowed {
                    report(.microphoneDenied)
                } else if startsAfterPermission {
                    beginRecording()
                }
            }
        }
    }

    private func beginRecording() {
        problem = nil
        notice = nil
        showStandIn(nil)
        var created: Recording?
        // The user may have removed the vendor while macOS asked about the microphone.
        guard let format = services.recordingFormat() else { return report(.missingKey) }
        do {
            let recording = try services.recordings.makeRecording(format)
            created = recording
            try services.recorder.start(writingTo: recording.url)
            self.recording = recording
        } catch {
            if let created { services.recordings.discard(created) }
            return report(.cannotRecord(error))
        }
        startedOffline = services.isOffline()
        destination = requestedDestination
        recordingStartedAt = Date()
        state = .recording
        services.cancelKey.arm { [weak self] in self?.cancel() }
        lengthLimit = Task { [weak self, maximumLength] in
            try? await Task.sleep(for: maximumLength)
            guard !Task.isCancelled else { return }
            self?.finishRecording(stoppedEarly: false)
        }
    }

    private func stopRecorder() -> TimeInterval {
        lengthLimit?.cancel()
        lengthLimit = nil
        services.cancelKey.disarm()
        recording = nil
        return services.recorder.stop()
    }

    private func recorderStoppedByItself() {
        guard state == .recording else { return }
        finishRecording(stoppedEarly: true)
    }

    private func finishRecording(stoppedEarly: Bool) {
        guard state == .recording, let recording else { return }
        let length = stopRecorder()
        guard length >= Self.minimumLength else {
            services.recordings.discard(recording)
            state = .idle
            if stoppedEarly { report(.nothingRecorded) }
            return
        }
        let destination = self.destination
        transcribe(recording, forgetsSilence: length < Self.minimumSilence && !stoppedEarly) { [services] transcript in
            switch destination {
            case .cursor: break
            case .window: return
            case .appending(let target):
                // If that fails, the text is still in the history as a transcript of its own.
                try? services.append(transcript.id, target)
                return
            }
            switch await services.output.paste(transcript.text) {
            case .pasted: if stoppedEarly { self.report(.stoppedEarly) }
            case .copied:
                self.notice = "The text is on the clipboard. Press Command-V to paste it."
                if stoppedEarly { self.report(.stoppedEarly) }
            case .needsAccessibility: self.report(.accessibilityMissing)
            case .failed: self.report(.pasteFailed)
            }
        }
    }

    /// Returns whether there was anything worth keeping.
    private func keepRecordingForLater() -> Bool {
        guard let recording else { return false }
        let isLongEnough = stopRecorder() >= Self.minimumLength
        if isLongEnough {
            services.recordings.keepForRetry(recording)
        } else {
            services.recordings.discard(recording)
        }
        state = .idle
        return isLongEnough
    }

    // MARK: - Transcribing

    private func showStandIn(_ vendor: Vendor?) {
        standInTimer?.cancel()
        standInTimer = nil
        if standIn != vendor { standIn = vendor }
        guard vendor != nil else { return }
        standInTimer = Task { [weak self, standInLength] in
            try? await Task.sleep(for: standInLength)
            guard !Task.isCancelled else { return }
            self?.standIn = nil
        }
    }

    private func endTranscription() {
        services.cancelKey.disarm()
        transcription = nil
        recording = nil
    }

    /// The processor saves the transcript, or keeps the audio if it fails, before it returns.
    private func transcribe(
        _ recording: Recording, forgetsSilence: Bool = false, deliver: @escaping @MainActor (Transcript) async -> Void
    ) {
        self.recording = recording
        state = .transcribing
        services.cancelKey.arm { [weak self] in self?.cancelTranscription() }
        let chosen = services.vendor()
        let useOriginal: @MainActor @Sendable () -> Void = { [weak self] in self?.useOriginal() }
        transcription = Task {
            do {
                let transcript = try await services.processor.process(recording) {
                    state = .correcting
                    services.cancelKey.arm(useOriginal)
                }
                // After a cancellation the state belongs to the next dictation, which may have started already.
                guard !Task.isCancelled else { return }
                endTranscription()
                await deliver(transcript)
                if let used = transcript.vendor, let chosen, used != chosen { showStandIn(used) }
            } catch {
                guard !Task.isCancelled else { return }
                endTranscription()
                let reason = (error as? VendorError)?.reason ?? error as? TranscriptionError
                if forgetsSilence, reason == .noSpeech {
                    services.recordings.discard(recording)
                } else {
                    report(.transcriptionFailed(error))
                }
            }
            state = .idle
        }
    }
}
