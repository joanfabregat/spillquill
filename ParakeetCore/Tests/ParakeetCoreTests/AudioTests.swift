import AVFoundation
import Testing
@testable import ParakeetCore

struct AudioTests {
    /// A tone of 440 Hz, longer than what is read at once.
    @Test(arguments: [(24_000.0, 1), (16_000.0, 1), (48_000.0, 2)] as [(Double, AVAudioChannelCount)])
    func readsAnyFormat(_ rate: Double, _ channels: AVAudioChannelCount) throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * 5))!
        buffer.frameLength = buffer.frameCapacity
        for channel in 0..<Int(channels) {
            for index in 0..<Int(buffer.frameLength) { buffer.floatChannelData![channel][index] = Float(sin(Double(index) / rate * 440 * 2 * .pi)) / 2 }
        }
        do {
            // Closed at the end of this block, which writes the last part.
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels, AVLinearPCMBitDepthKey: 16,
            ])
            try file.write(from: buffer)
        }
        let samples = try Audio.samples(of: url)
        #expect(abs(samples.count - 5 * Audio.rate) < 50)
        // 440 Hz crosses zero 880 times a second, also where two parts meet.
        let crossings = zip(samples, samples.dropFirst()).count { ($0 < 0) != ($1 < 0) }
        #expect(abs(crossings - 4400) < 5)
        #expect(samples.map(abs).max()! > 0.4)
    }
}
