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

/// Writes speech straight to disk as small mono AAC files: one hour is about 14 MB, under every vendor's limit.
@MainActor
final class AudioRecorder: NSObject, AudioRecording {
    nonisolated static let format: [String: any Sendable] = [
        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
        AVSampleRateKey: 24_000.0,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 32_000,
    ]

    var onUnexpectedStop: (@MainActor () -> Void)?

    private let microphone: MicrophoneChoice
    private var recorder: (any AudioCapture)?
    private var watchdog: Task<Void, Never>?

    init(microphone: MicrophoneChoice) {
        self.microphone = microphone
    }

    func start(writingTo url: URL) throws {
        guard microphone.inUse != nil else { throw RecorderError.noInputDevice }
        let recorder: any AudioCapture = if let selected = microphone.connectedSelection {
            try startRecording(from: selected, to: url)
        } else {
            try startDefaultRecording(to: url)
        }
        self.recorder = recorder
        watchdog = Task { [weak self] in await self?.watch(recorder) }
    }

    private func startRecording(from microphone: Microphone, to url: URL) throws -> MicrophoneRecording {
        let recording = try MicrophoneRecording(url: url, settings: Self.format, microphoneID: microphone.id)
        try recording.start()
        return recording
    }

    private func startDefaultRecording(to url: URL) throws -> AVAudioRecorder {
        let recorder = try AVAudioRecorder(url: url, settings: Self.format)
        recorder.delegate = self
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            recorder.delegate = nil
            recorder.stop()
            throw RecorderError.couldNotStart
        }
        return recorder
    }

    var level: Double {
        recorder.map { Self.level(decibels: $0.averagePower) } ?? 0
    }

    /// Room noise is around -50 dB and clear speech near the microphone around -15 dB.
    nonisolated static func level(decibels: Float) -> Double {
        min(max((Double(decibels) + 50) / 35, 0), 1)
    }

    func stop() -> TimeInterval {
        watchdog?.cancel()
        watchdog = nil
        guard let recorder else { return 0 }
        self.recorder = nil
        (recorder as? AVAudioRecorder)?.delegate = nil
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
    private func watch(_ recorder: any AudioCapture) async {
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

/// Audio on its way from a microphone into a file.
private protocol AudioCapture: AnyObject {
    var url: URL { get }
    var currentTime: TimeInterval { get }
    /// In decibels below the maximum.
    var averagePower: Float { get }
    var isRecording: Bool { get }
    func stop()
}

extension MicrophoneRecording: AudioCapture {}

extension AVAudioRecorder: AudioCapture {
    fileprivate var averagePower: Float {
        updateMeters()
        return averagePower(forChannel: 0)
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
