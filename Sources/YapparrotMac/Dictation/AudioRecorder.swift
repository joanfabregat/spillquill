import AVFoundation

enum RecorderError: LocalizedError {
    case noInputDevice
    case couldNotStart

    var errorDescription: String? {
        switch self {
        case .noInputDevice: "No microphone was found. Connect one and try again."
        case .couldNotStart: "The microphone could not be started. Check it in System Settings > Sound."
        }
    }
}

/// Writes speech straight to disk as small mono AAC files: one hour is about 14 MB, under OpenAI's 25 MB limit.
@MainActor
final class AudioRecorder: NSObject, AudioRecording {
    nonisolated static let format: [String: any Sendable] = [
        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
        AVSampleRateKey: 24_000.0,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 32_000,
    ]

    var onUnexpectedStop: (@MainActor () -> Void)?

    private var recorder: AVAudioRecorder?
    private var watchdog: Task<Void, Never>?

    func start(writingTo url: URL) throws {
        guard AVCaptureDevice.default(for: .audio) != nil else { throw RecorderError.noInputDevice }
        let recorder = try AVAudioRecorder(url: url, settings: Self.format)
        recorder.delegate = self
        guard recorder.record() else {
            recorder.delegate = nil
            recorder.stop()
            throw RecorderError.couldNotStart
        }
        self.recorder = recorder
        watchdog = Task { [weak self] in await self?.watch(recorder) }
    }

    func stop() -> TimeInterval {
        watchdog?.cancel()
        watchdog = nil
        guard let recorder else { return 0 }
        self.recorder = nil
        recorder.delegate = nil
        // `currentTime` is only valid while recording, so it has to be read before stopping.
        let time = recorder.currentTime
        recorder.stop()
        return time > 0 ? time : Self.length(of: recorder.url)
    }

    nonisolated static func length(of url: URL) -> TimeInterval {
        guard let file = try? AVAudioFile(forReading: url) else { return 0 }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    /// Unplugging a microphone does not always reach the delegate, so also check that time moves forward.
    private func watch(_ recorder: AVAudioRecorder) async {
        var lastTime: TimeInterval = -1
        var lastProgress = ContinuousClock.now
        while true {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let time = recorder.currentTime
            if time > lastTime {
                lastTime = time
                lastProgress = .now
            }
            // Five seconds, because Bluetooth microphones can be slow to start.
            if !recorder.isRecording || lastProgress.duration(to: .now) > .seconds(5) {
                onUnexpectedStop?()
                return
            }
        }
    }

    private func stoppedByItself(_ id: ObjectIdentifier) {
        guard let recorder, ObjectIdentifier(recorder) == id else { return }
        onUnexpectedStop?()
    }
}

extension AudioRecorder: AVAudioRecorderDelegate {
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let id = ObjectIdentifier(recorder)
        Task { @MainActor in stoppedByItself(id) }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        let id = ObjectIdentifier(recorder)
        Task { @MainActor in stoppedByItself(id) }
    }
}
