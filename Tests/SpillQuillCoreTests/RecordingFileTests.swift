import AVFoundation
import Foundation
import Testing
@testable import SpillQuillCore

/// Writes a 440 Hz tone in small pieces, as a microphone would.
func writeTone(to url: URL, seconds: Double) throws {
    let file = try RecordingFile(url)
    let rate = file.inputFormat.sampleRate
    let total = Int(seconds * rate)
    var start = 0
    while start < total {
        let count = min(Int(rate / 20), total - start)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.inputFormat, frameCapacity: AVAudioFrameCount(count))
        )
        buffer.frameLength = AVAudioFrameCount(count)
        for frame in 0..<count {
            buffer.floatChannelData![0][frame] = sin(Float(start + frame) * 2 * .pi * 440 / Float(rate)) / 2
        }
        try file.write(buffer)
        start += count
    }
    try file.close()
}

struct RecordingFileTests {
    private let files: TemporaryDirectory

    init() throws { files = try TemporaryDirectory() }

    /// The loudness and the pitch of the middle of a file.
    private func tone(in url: URL) throws -> (level: Float, hertz: Double) {
        let wav = files.url.appending(path: "\(UUID().uuidString).wav")
        try RecordingFile.convert(url, to: wav)
        let file = try AVAudioFile(forReading: wav)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        )
        try file.read(into: buffer)
        let count = Int(buffer.frameLength)
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: count)[(count / 4)..<(3 * count / 4)]
        let crossings = zip(samples, samples.dropFirst()).count { $0 < 0 && $1 >= 0 }
        let level = (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
        return (level, Double(crossings) / (Double(samples.count) / file.processingFormat.sampleRate))
    }

    @Test(arguments: RecordingFormat.allCases) func recordsLive(_ format: RecordingFormat) throws {
        let url = files.url.appending(path: "tone.\(format.rawValue)")
        try writeTone(to: url, seconds: 3.21)
        #expect(abs(RecordingFile.length(of: url) - 3.21) < 0.1)
        #expect(try permissions(of: url) == 0o600)
        let (level, hertz) = try tone(in: url)
        #expect(abs(level - 0.354) < 0.03)
        #expect(abs(hertz - 440) < 3)
    }

    @Test(arguments: RecordingFormat.allCases, RecordingFormat.allCases)
    func convertsForAnotherVendor(from: RecordingFormat, to: RecordingFormat) throws {
        let source = files.url.appending(path: "source.\(from.rawValue)")
        let target = files.url.appending(path: "target.\(to.rawValue)")
        try writeTone(to: source, seconds: 2)
        try RecordingFile.convert(source, to: target)
        #expect(abs(RecordingFile.length(of: target) - 2) < 0.1)
        #expect(abs(try tone(in: target).hertz - 440) < 3)
    }

    @Test(arguments: RecordingFormat.allCases) func refusesADamagedRecording(_ format: RecordingFormat) throws {
        let damaged = try files.file("damaged.\(format.rawValue)")
        #expect(RecordingFile.length(of: damaged) == 0)
        #expect(throws: TranscriptionError.unreadableRecording) {
            try RecordingFile.convert(damaged, to: files.url.appending(path: "target.wav"))
        }
    }
}

/// Remembers what it was asked to transcribe.
private actor Listener: Transcribing {
    private(set) var received: [URL] = []

    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        #expect(RecordingFile.length(of: url) > 0)
        received.append(url)
        return "Hello"
    }
}

@MainActor
struct ChosenVendorFormatTests {
    @Test(arguments: Vendor.allCases) func convertsOnlyForAnotherVendor(_ vendor: Vendor) async throws {
        let files = try TemporaryDirectory(), temporary = try TemporaryDirectory()
        let listener = Listener()
        let choice = VendorChoice(ready: [vendor], defaults: try TemporaryDefaults().defaults)
        let transcriber = ChosenVendorTranscriber(
            choice: choice, transcribers: [vendor: listener], temporaryDirectory: temporary.url
        )
        for format in RecordingFormat.allCases {
            let url = files.url.appending(path: "a.\(format.rawValue)")
            try writeTone(to: url, seconds: 1)
            _ = try await transcriber.transcribe(fileAt: url, options: .init())
            let sent = try #require(await listener.received.last)
            #expect(RecordingFormat(of: sent) == vendor.recordingFormat)
            #expect((sent == url) == (format == vendor.recordingFormat))
        }
        #expect(temporary.contents.isEmpty)
    }
}
