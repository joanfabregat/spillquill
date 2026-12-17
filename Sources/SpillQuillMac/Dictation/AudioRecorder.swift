import Foundation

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

/// Writes speech straight to disk, in the format that the file extension stands for.
@MainActor
final class AudioRecorder: AudioRecording {
    var onUnexpectedStop: (@MainActor () -> Void)?

    private let microphone: MicrophoneChoice
    private var recorder: MicrophoneRecording?
    private var watchdog: Task<Void, Never>?

    init(microphone: MicrophoneChoice) {
        self.microphone = microphone
    }

    func start(writingTo url: URL) throws {
        guard let microphone = microphone.inUse else { throw RecorderError.noInputDevice }
        let recorder = try MicrophoneRecording(url: url, microphoneID: microphone.id)
        try recorder.start()
        self.recorder = recorder
        watchdog = Task { [weak self] in await self?.watch(recorder) }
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
        recorder.stop()
        return recorder.currentTime
    }

    /// Nothing tells when a microphone is unplugged, so check that it is there and that time moves forward.
    private func watch(_ recorder: MicrophoneRecording) async {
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
}
