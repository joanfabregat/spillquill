import AudioToolbox
import AVFoundation
import SpillQuillCore

/// Records from one particular microphone, and encodes while it does.
///
/// The audio arrives on a thread of the audio system. The lock guards everything that thread shares with the rest.
final class MicrophoneRecording: @unchecked Sendable {
    private static let bufferCount = 4
    /// Short, because whatever is in an unfinished buffer can be lost at the end of a recording.
    private static let bufferLength = 0.05

    private let microphoneID: String
    private let format: AVAudioFormat
    private var queue: AudioQueueRef?

    private let lock = NSLock()
    private var file: RecordingFile?
    private var frames: AVAudioFramePosition = 0
    private var decibels: Float = -160
    private var hasFailed = false

    /// Outside any main actor code, where Swift would take it for main actor code too and stop the app.
    private static let callback: AudioQueueInputCallback = { context, queue, buffer, _, _, _ in
        guard let context else { return }
        Unmanaged<MicrophoneRecording>.fromOpaque(context).takeUnretainedValue().receive(buffer.pointee)
        // Refused once the queue is stopping, which is fine.
        AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
    }

    /// Prepares everything but does not turn the microphone on yet. Without a URL, it only measures the loudness.
    init(url: URL?, microphoneID: String) throws {
        self.microphoneID = microphoneID
        let file = try url.map(RecordingFile.init)
        self.file = file
        guard let format = file?.inputFormat ?? AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1) else {
            throw RecorderError.couldNotStart
        }
        self.format = format

        // Unretained is safe: `stop()` runs at the latest in `deinit`, and no audio arrives after it.
        try Self.check(AudioQueueNewInput(
            format.streamDescription, Self.callback, Unmanaged.passUnretained(self).toOpaque(), nil, nil, 0, &queue
        ))
        guard let queue else { throw RecorderError.couldNotStart }
        let id = microphoneID as CFString
        try withExtendedLifetime(id) {
            var reference = Unmanaged.passUnretained(id)
            try Self.check(AudioQueueSetProperty(
                queue, kAudioQueueProperty_CurrentDevice, &reference, UInt32(MemoryLayout.size(ofValue: reference))
            ))
        }
        let bytes = UInt32(format.sampleRate * Self.bufferLength) * format.streamDescription.pointee.mBytesPerFrame
        for _ in 0..<Self.bufferCount {
            var buffer: AudioQueueBufferRef?
            try Self.check(AudioQueueAllocateBuffer(queue, bytes, &buffer))
            if let buffer { try Self.check(AudioQueueEnqueueBuffer(queue, buffer, 0, nil)) }
        }
    }

    deinit { stop() }

    func start() throws {
        guard let queue else { throw RecorderError.couldNotStart }
        try Self.check(AudioQueueStart(queue, nil))
    }

    /// Closes the file before returning.
    func stop() {
        if let queue {
            // Both wait until the last audio has been received.
            AudioQueueStop(queue, true)
            AudioQueueDispose(queue, true)
        }
        queue = nil
        lock.withLock {
            do { try file?.close() } catch { hasFailed = true }
            file = nil
        }
    }

    var currentTime: TimeInterval { lock.withLock { Double(frames) / format.sampleRate } }

    /// The average loudness of the latest audio, in decibels below the maximum.
    var averagePower: Float { lock.withLock { decibels } }

    /// False once the microphone is unplugged or the file cannot be written.
    var isRecording: Bool {
        !lock.withLock { hasFailed } && AVCaptureDevice(uniqueID: microphoneID) != nil
    }

    private func receive(_ buffer: AudioQueueBuffer) {
        let count = Int(buffer.mAudioDataByteSize) / MemoryLayout<Float>.size
        write(UnsafeBufferPointer(start: buffer.mAudioData.assumingMemoryBound(to: Float.self), count: count))
    }

    func write(_ samples: UnsafeBufferPointer<Float>) {
        guard !samples.isEmpty, let source = samples.baseAddress,
              let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let target = audio.floatChannelData?[0] else { return }
        target.update(from: source, count: samples.count)
        audio.frameLength = AVAudioFrameCount(samples.count)
        let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        lock.withLock {
            guard !hasFailed else { return }
            do {
                try file?.write(audio)
                frames += AVAudioFramePosition(samples.count)
                decibels = 10 * log10(max(power, 1e-16))
            } catch {
                hasFailed = true
            }
        }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw RecorderError.couldNotStart }
    }
}
