import AVFoundation
import Foundation

/// Speech as Opus in an Ogg file: RFC 6716, 7845 and 3533. macOS has the encoder but cannot write the file.
///
/// What was written can be read even if the app never gets to `close`, except for the last second.
final class OggOpusFile {
    /// Speech recognition works as well as with the original at 24 kbit/s. This leaves a margin.
    static let bitRate = 32_000
    /// Speech has little above 8 kHz. Leaving that out gives more room to the rest.
    private static let sampleRate = RecordingFormat.ogg.sampleRate
    private static let packetsPerPage = 50
    /// Ogg counts Opus in 48 kHz samples, whatever the real rate is.
    private static let positionRate = 48_000.0
    private static let samplesPerPacket = 960

    let inputFormat: AVAudioFormat
    private let converter: AVAudioConverter
    private let packets: AVAudioCompressedBuffer
    private let output: FileHandle
    private let serial = UInt32.random(in: 1...UInt32.max)
    private var pageNumber: UInt32 = 0
    private var waiting: [Data] = []
    private var samples = 0
    /// How much silence the encoder puts first, which players leave out. Only known once it has started.
    private var skipped: Int?
    private var writtenFrames = 0

    init(_ url: URL) throws {
        guard let input = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1),
              let opus = Self.opusFormat, let converter = AVAudioConverter(from: input, to: opus) else {
            throw CocoaError(.fileWriteUnknown)
        }
        converter.bitRate = Self.bitRate
        inputFormat = input
        self.converter = converter
        packets = AVAudioCompressedBuffer(
            format: opus, packetCapacity: AVAudioPacketCount(Self.packetsPerPage),
            maximumPacketSize: converter.maximumOutputPacketSize
        )
        try PrivateFiles.createFile(url)
        output = try FileHandle(forWritingTo: url)
    }

    private static var opusFormat: AVAudioFormat? {
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(sampleRate / 50), mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0,
            mReserved: 0
        )
        return AVAudioFormat(streamDescription: &description)
    }

    func write(_ audio: AVAudioPCMBuffer) throws {
        guard audio.frameLength > 0 else { return }
        writtenFrames += Int(audio.frameLength)
        try encode(audio)
    }

    func close() throws {
        try encode(nil)
        try writeHeaderOnce()
        let length = Double(writtenFrames) / Self.sampleRate * Self.positionRate
        try writeWaiting(flags: 4, limit: (skipped ?? 0) + Int(length))
        try output.close()
    }

    /// Nil ends the recording.
    private func encode(_ audio: AVAudioPCMBuffer?) throws {
        var rest = audio
        while true {
            var problem: NSError?
            let status = converter.convert(to: packets, error: &problem) { _, status in
                defer { rest = nil }
                status.pointee = rest != nil ? .haveData : audio == nil ? .endOfStream : .noDataNow
                return rest
            }
            if let problem { throw problem }
            for index in 0..<Int(packets.packetCount) {
                guard let packet = packets.packetDescriptions?[index] else { break }
                try writeHeaderOnce()
                // The last page is special, so one is only written once there is more to come.
                if waiting.count == Self.packetsPerPage { try writeWaiting(flags: 0, limit: .max) }
                waiting.append(Data(
                    bytes: packets.data + Int(packet.mStartOffset), count: Int(packet.mDataByteSize)
                ))
            }
            if status != .haveData || packets.packetCount == 0 { return }
        }
    }

    private func writeHeaderOnce() throws {
        guard skipped == nil else { return }
        let skipped = Int(Double(converter.primeInfo.leadingFrames) * Self.positionRate / Self.sampleRate)
        self.skipped = skipped
        var head = Data("OpusHead".utf8)
        head.append(contentsOf: [1, 1]) // Version and channels
        head.append(littleEndian: UInt16(skipped))
        head.append(littleEndian: UInt32(Self.sampleRate))
        head.append(contentsOf: [0, 0, 0]) // No gain, plain mono
        try writePage([head], flags: 2, position: 0)
        var tags = Data("OpusTags".utf8)
        tags.append(littleEndian: UInt32(0)) // No program name
        tags.append(littleEndian: UInt32(0)) // No comments
        try writePage([tags], flags: 0, position: 0)
    }

    private func writeWaiting(flags: UInt8, limit: Int) throws {
        samples += waiting.count * Self.samplesPerPacket
        try writePage(waiting, flags: flags, position: min(samples, limit))
        waiting = []
    }

    private func writePage(_ packets: [Data], flags: UInt8, position: Int) throws {
        // A packet's length is a series of 255s and a smaller number. 32 kbit/s is far below the limit of a page.
        let lengths = packets.flatMap { Array(repeating: UInt8(255), count: $0.count / 255) + [UInt8($0.count % 255)] }
        guard lengths.count <= 255 else { throw TranscriptionError.unreadableRecording }
        var page = Data("OggS".utf8)
        page.append(contentsOf: [0, flags])
        page.append(littleEndian: UInt64(position))
        page.append(littleEndian: serial)
        page.append(littleEndian: pageNumber)
        page.append(littleEndian: UInt32(0)) // The checksum, once the rest is known
        page.append(UInt8(lengths.count))
        page.append(contentsOf: lengths)
        for packet in packets { page.append(packet) }
        var checksum = Data()
        checksum.append(littleEndian: Self.checksum(page))
        page.replaceSubrange(22..<26, with: checksum)
        try output.write(contentsOf: page)
        pageNumber += 1
    }

    private static let checksumTable: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index) << 24) { value, _ in (value << 1) ^ (value >> 31 == 1 ? 0x04C1_1DB7 : 0) }
    }

    static func checksum(_ data: Data) -> UInt32 {
        data.reduce(0) { ($0 << 8) ^ checksumTable[Int(UInt8($0 >> 24) ^ $1)] }
    }
}

// MARK: - Reading

/// Only for files that this app wrote: older versions of macOS may not be able to read Ogg.
extension OggOpusFile {
    private struct Contents {
        var packets: [Data] = []
        /// The end of the audio, with the silence that comes first.
        var end = 0
        var skipped = 0
    }

    static func length(of url: URL) -> TimeInterval {
        guard let contents = try? contents(of: url) else { return 0 }
        return Double(max(contents.end - contents.skipped, 0)) / positionRate
    }

    /// Hands over a converter to plain samples, and a function that returns what to put in, until it returns nil.
    static func read(
        _ url: URL, as format: AVAudioFormat, with use: (AVAudioConverter, () throws -> AVAudioBuffer?) throws -> Void
    ) throws {
        let contents = try contents(of: url)
        guard !contents.packets.isEmpty, let opus = opusFormat,
              let converter = AVAudioConverter(from: opus, to: format) else {
            throw TranscriptionError.unreadableRecording
        }
        var rest = contents.packets[...]
        try use(converter) {
            guard let packet = rest.popFirst() else { return nil }
            let buffer = AVAudioCompressedBuffer(format: opus, packetCapacity: 1, maximumPacketSize: packet.count)
            packet.copyBytes(to: buffer.data.assumingMemoryBound(to: UInt8.self), count: packet.count)
            buffer.byteLength = UInt32(packet.count)
            buffer.packetCount = 1
            buffer.packetDescriptions?[0] = AudioStreamPacketDescription(
                mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(packet.count)
            )
            return buffer
        }
    }

    /// Stops at the first page that is incomplete.
    private static func contents(of url: URL) throws -> Contents {
        let file = [UInt8](try Data(contentsOf: url))
        var contents = Contents()
        var start = 0, page = 0
        while file.count >= start + 27, file[start..<start + 4].elementsEqual("OggS".utf8) {
            let lengths = file[(start + 27)...].prefix(Int(file[start + 26]))
            var position = start + 27 + lengths.count
            let next = position + lengths.reduce(0) { $0 + Int($1) }
            guard next <= file.count else { break }
            if page == 0 {
                guard next >= position + 19, file[position..<position + 8].elementsEqual("OpusHead".utf8) else { break }
                contents.skipped = Int(file[position + 10]) | Int(file[position + 11]) << 8
            } else if page > 1 {
                var length = 0
                for part in lengths {
                    length += Int(part)
                    if part == 255 { continue }
                    contents.packets.append(Data(file[position..<position + length]))
                    position += length
                    length = 0
                }
                // Far from its largest value, so seven bytes are enough.
                contents.end = file[(start + 6)..<(start + 13)].reversed().reduce(0) { $0 << 8 | Int($1) }
            }
            start = next
            page += 1
        }
        return contents
    }
}

private extension Data {
    mutating func append(littleEndian value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
