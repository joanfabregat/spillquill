import AVFoundation

/// Sound as the model hears it: 16,000 samples per second, one channel.
enum Audio {
    static let rate = 16_000

    /// Reads and converts a little at a time: a long recording takes a lot of memory otherwise.
    static func samples(of url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard file.length > 0 else { return [] }
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(rate), channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: target),
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 15),
              let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 1 << 15)
        else { throw CocoaError(.fileReadCorruptFile) }
        var samples: [Float] = []
        samples.reserveCapacity(Int(Double(file.length) * Double(rate) / format.sampleRate) + 1024)
        // The converter calls this before `convert` returns, on the same thread.
        nonisolated(unsafe) var readFailure: (any Error)?
        nonisolated(unsafe) let (source, buffer) = (file, input)
        while true {
            var failure: NSError?
            let status = converter.convert(to: output, error: &failure) { _, status in
                do {
                    guard source.framePosition < source.length else { status.pointee = .endOfStream; return nil }
                    try source.read(into: buffer)
                    status.pointee = .haveData
                    return buffer
                } catch {
                    readFailure = error
                    status.pointee = .endOfStream
                    return nil
                }
            }
            if let error = readFailure ?? failure { throw error }
            if let channel = output.floatChannelData?[0] {
                samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
            }
            if status != .haveData { return samples }
        }
    }

    /// How loud each 20 ms is.
    static func loudness(of samples: ArraySlice<Float>) -> [Float] {
        stride(from: samples.startIndex, to: samples.endIndex, by: step).map { start in
            let part = samples[start..<min(start + step, samples.endIndex)]
            return (part.reduce(Float(0)) { $0 + $1 * $1 } / Float(part.count)).squareRoot()
        }
    }

    static let step = rate / 50

    /// What counts as speech in a recording. It follows the recording's own level, so that a quiet one works too.
    static func speechLevel(_ loudness: [Float]) -> Float {
        // Digital silence says nothing about how loud the speaker is.
        let heard = loudness.filter { $0 > 0 }.sorted()
        guard !heard.isEmpty else { return 0.008 }
        return min(0.008, max(0.0005, heard[heard.count * 3 / 4] * 0.3))
    }
}

