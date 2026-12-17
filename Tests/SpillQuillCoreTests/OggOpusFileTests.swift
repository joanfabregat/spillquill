import AVFoundation
import Foundation
import Testing
@testable import SpillQuillCore

struct OggOpusFileTests {
    private let files: TemporaryDirectory

    init() throws { files = try TemporaryDirectory() }

    private struct Page {
        let flags: UInt8
        let position: Int
        let number: Int
        let packets: [Data]
        let hasValidChecksum: Bool
    }

    private func pages(_ file: Data) throws -> [Page] {
        var pages: [Page] = []
        var rest = Data(file)
        func number(_ range: Range<Int>) -> Int { rest[range].reversed().reduce(0) { $0 << 8 | Int($1) } }
        while !rest.isEmpty {
            try #require(rest.starts(with: Data("OggS".utf8)))
            let lengths = rest[27..<27 + Int(rest[26])]
            let size = 27 + lengths.count + lengths.reduce(0) { $0 + Int($1) }
            var blank = Data(rest[..<size])
            blank.replaceSubrange(22..<26, with: Data(count: 4))
            var packets: [Data] = [], start = 27 + lengths.count, length = 0
            for part in lengths {
                length += Int(part)
                if part == 255 { continue }
                packets.append(Data(rest[start..<start + length]))
                start += length
                length = 0
            }
            pages.append(Page(
                flags: rest[5], position: number(6..<14), number: number(18..<22), packets: packets,
                hasValidChecksum: number(22..<26) == Int(OggOpusFile.checksum(blank))
            ))
            rest = Data(rest[size...])
        }
        return pages
    }

    private func recording(seconds: Double) throws -> URL {
        let url = files.url.appending(path: "recording.m4a")
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 24_000.0, AVNumberOfChannelsKey: 1,
        ])
        let count = AVAudioFrameCount(seconds * 24_000)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count))
        buffer.frameLength = count
        for frame in 0..<Int(count) { buffer.floatChannelData![0][frame] = sin(Float(frame) * 0.1) / 2 }
        try file.write(from: buffer)
        file.close()
        return url
    }

    @Test(arguments: [0.3, 1, 5.5]) func writesAWholeRecording(seconds: Double) throws {
        let url = files.url.appending(path: "audio.ogg")
        try OggOpusFile.convert(recording(seconds: seconds), to: url)
        let data = try Data(contentsOf: url)
        let pages = try pages(data)
        #expect(pages.allSatisfy { $0.hasValidChecksum })
        #expect(pages.map(\.number) == Array(0..<pages.count))
        #expect(pages.first?.flags == 2)
        #expect(pages.last?.flags == 4)
        let head = try #require(pages[0].packets.first)
        #expect(head.count == 19 && head.starts(with: Data("OpusHead".utf8)))
        #expect(pages[1].packets.first?.starts(with: Data("OpusTags".utf8)) == true)

        let skipped = Int(head[10]) | Int(head[11]) << 8
        let audio = pages.dropFirst(2)
        let end = try #require(audio.last?.position)
        #expect(abs(Double(end - skipped) / 48_000 - seconds) < 0.1)
        let packetCount = audio.map(\.packets.count).reduce(0, +)
        #expect(packetCount * 960 >= end)
        #expect(zip(audio, audio.dropFirst()).allSatisfy { $0.position < $1.position })
        #expect(try permissions(of: url) == 0o600)
        // Well below the 260 kB a minute of the recording itself, with room for the headers.
        #expect(Double(data.count) < 4500 * seconds + 1000)
    }

    /// The published check value for this kind of checksum.
    @Test func computesChecksums() {
        #expect(OggOpusFile.checksum(Data("123456789".utf8)) == 0x89A1_897F)
    }

    @Test func refusesADamagedRecording() throws {
        let damaged = try files.file("damaged.m4a")
        let target = files.url.appending(path: "audio.ogg")
        #expect(throws: TranscriptionError.unreadableRecording) {
            try OggOpusFile.convert(damaged, to: target)
        }
    }
}
