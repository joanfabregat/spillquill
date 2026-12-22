import AVFAudio
import Foundation
import Observation

/// One dictation at a time: record, transcribe, save, hand over the text. Used by the app and by the keyboard.
@MainActor
@Observable
final class Dictation {
    enum Phase: Equatable { case idle, starting, recording, transcribing }

    struct Problem: Equatable {
        let message: String
        let isOffline: Bool
        /// The recording is kept, so the same audio can be sent again.
        let canRetry: Bool
        /// No dictation engine is set up yet, so the app offers to open its settings.
        var needsEngine = false
    }

    private(set) var phase = Phase.idle
    private(set) var problem: Problem?
    private(set) var seconds = 0
    private(set) var level = 0.0
    /// Called with each finished text, after it was saved.
    @ObservationIgnored var onText: (Transcript) -> Void = { _ in }
    @ObservationIgnored let recorder: any AudioRecorder
    @ObservationIgnored private let services: Services
    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var failed: Recording?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?
    /// iOS silenced the microphone, so the text stops earlier than the speaker did.
    @ObservationIgnored private var wasCutShort = false

    init(services: Services, recorder: any AudioRecorder) {
        self.services = services
        self.recorder = recorder
    }

    var isBusy: Bool { phase != .idle }

    func start() {
        guard phase == .idle else { return }
        dismissProblem()
        guard let vendor = services.engine else {
            // Parakeet may be on in the app, which the keyboard cannot use.
            let message = services.defaults.bool(forKey: "parakeetInApp")
                ? "The keyboard needs an online dictation engine. Parakeet works only inside the SpillQuill app."
                : "Choose a dictation engine and add your key in the SpillQuill app."
            problem = Problem(message: message, isOffline: false, canRetry: false, needsEngine: true)
            return
        }
        if AVAudioApplication.shared.recordPermission == .denied {
            problem = Problem(
                message: "SpillQuill can’t use the microphone. Allow it in Settings, Privacy, Microphone.",
                isOffline: false, canRetry: false
            )
            return
        }
        let recording: Recording
        do {
            recording = try services.recordings.makeRecording(vendor.recordingFormat)
        } catch {
            show(error)
            return
        }
        self.recording = recording
        phase = .starting
        seconds = 0
        wasCutShort = false
        recorder.onInterruption = { [weak self] reason in self?.interrupted(because: reason) }
        work = Task { [self] in
            do {
                try await recorder.start(writingTo: recording.url)
                guard !Task.isCancelled else { return }
                phase = .recording
                clock = Task { [weak self] in await self?.tick() }
            } catch {
                guard !Task.isCancelled else { return }
                services.recordings.discard(recording)
                self.recording = nil
                phase = .idle
                show(error)
            }
        }
    }

    func stop() {
        guard phase == .recording, let recording else { return }
        phase = .transcribing
        clock?.cancel()
        level = 0
        work = Task { [self] in
            do {
                _ = try await recorder.stop()
            } catch {
                guard !Task.isCancelled else { return }
                services.recordings.discard(recording)
                self.recording = nil
                phase = .idle
                show(error)
                return
            }
            guard !Task.isCancelled else { return }
            await process(recording)
        }
    }

    /// Sends the kept recording again.
    func retry() {
        guard phase == .idle, let failed else { return }
        problem = nil
        self.failed = nil
        recording = failed
        phase = .transcribing
        work = Task { [self] in await process(failed) }
    }

    /// Stops without a text and deletes the audio.
    func cancel() {
        guard phase != .idle else { return }
        work?.cancel()
        clock?.cancel()
        let wasRecording = phase != .transcribing
        let recording = recording
        self.recording = nil
        phase = .idle
        level = 0
        Task { [self] in
            if wasRecording { _ = try? await recorder.stop() }
            if let recording { services.recordings.discard(recording) }
        }
    }

    /// Forgets the problem, and the recording that was kept for it.
    func dismissProblem() {
        problem = nil
        if let failed { services.recordings.discard(failed) }
        failed = nil
    }

    private func process(_ recording: Recording) async {
        do {
            let transcript = try await services.processor.process(recording)
            guard !Task.isCancelled else { return }
            self.recording = nil
            phase = .idle
            onText(transcript)
            if wasCutShort {
                wasCutShort = false
                problem = Problem(
                    message: "iOS turned the microphone off. The text stops there.", isOffline: false, canRetry: false
                )
            }
        } catch {
            guard !Task.isCancelled else { return }
            self.recording = nil
            phase = .idle
            // The processor keeps the audio for a retry.
            failed = recording
            show(error, canRetry: true)
        }
    }

    private func interrupted(because reason: String) {
        guard phase == .starting || phase == .recording else { return }
        cancel()
        problem = Problem(message: "Recording stopped: \(reason).", isOffline: false, canRetry: false)
    }

    /// No sound arrives any more: ends the recording as a tap would, so that what was said is kept.
    private func silenced() {
        guard phase == .recording else { return }
        wasCutShort = true
        stop()
    }

    private func show(_ error: any Error, canRetry: Bool = false) {
        let reason = (error as? VendorError)?.reason ?? error as? TranscriptionError
        if reason == .noNetwork {
            problem = Problem(message: "You’re offline. Your recording is kept.", isOffline: true, canRetry: canRetry)
            return
        }
        // The page reports a refused microphone in the browser's words.
        let text = error.localizedDescription
        let message = text.hasPrefix("NotAllowedError")
            ? "SpillQuill can’t use the microphone. Open the SpillQuill app once to allow it."
            : text
        problem = Problem(message: message, isOffline: false, canRetry: canRetry && reason != .noSpeech)
    }

    /// Keeps the page recording, and follows the level. Stops when the recording has not grown for three seconds.
    private func tick() async {
        var count = 0
        var length = recorder.seconds
        var grew = ContinuousClock.now
        while !Task.isCancelled {
            if count % 10 == 0 { recorder.beat() }
            count += 1
            level = recorder.level
            seconds = Int(recorder.seconds)
            if recorder.seconds != length {
                length = recorder.seconds
                grew = .now
            }
            if recorder.isSilenced || grew.duration(to: .now) > .seconds(3) { return silenced() }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
