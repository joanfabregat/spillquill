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

    @Test(arguments: [0.3, 1, 5.5]) func writesAWholeRecording(seconds: Double) throws {
        let url = files.url.appending(path: "audio.ogg")
        try writeTone(to: url, seconds: seconds)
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
        // About 290 kB a minute, with room for the headers.
        #expect(Double(data.count) < 6000 * seconds + 1000)
    }

    /// The published check value for this kind of checksum.
    @Test func computesChecksums() {
        #expect(OggOpusFile.checksum(Data("123456789".utf8)) == 0x89A1_897F)
    }

    /// As after a crash in the middle of a recording.
    @Test func readsWhatWasWrittenSoFar() throws {
        let url = files.url.appending(path: "audio.ogg")
        try writeTone(to: url, seconds: 5.5)
        let data = try Data(contentsOf: url)
        try data.prefix(data.count - 10).write(to: url)
        #expect(abs(RecordingFile.length(of: url) - 5) < 0.1)
        let wav = files.url.appending(path: "audio.wav")
        try RecordingFile.convert(url, to: wav)
        #expect(abs(RecordingFile.length(of: wav) - 5) < 0.1)
    }
}
