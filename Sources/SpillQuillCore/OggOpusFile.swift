import AVFoundation
import Foundation

/// Writes speech as Opus in an Ogg file: RFC 6716, 7845 and 3533. macOS has the encoder but cannot write the file.
struct OggOpusFile {
    /// Speech recognition works as well as with the original at this size, and less well at 20 kbit/s or below.
    static let bitRate = 24_000
    /// Speech has little above 8 kHz. Leaving that out gives more room to the rest.
    private static let sampleRate = 16_000.0
    private static let packetsPerPage = 50
    /// Ogg counts Opus in 48 kHz samples, whatever the real rate is.
    private static let samplesPerPacket = 960

    private let output: FileHandle
    private let serial = UInt32.random(in: 1...UInt32.max)
    private var pageNumber: UInt32 = 0
    private var waiting: [Data] = []
    private var samples = 0

    static func convert(_ source: URL, to destination: URL) throws {
        do {
            let input = try AVAudioFile(forReading: source)
            var description = AudioStreamBasicDescription(
                mSampleRate: sampleRate, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
                mFramesPerPacket: UInt32(sampleRate / 50), mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0,
                mReserved: 0
            )
            guard let format = AVAudioFormat(streamDescription: &description),
                  let converter = AVAudioConverter(from: input.processingFormat, to: format),
                  let pcm = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 1 << 14) else {
                throw TranscriptionError.unreadableRecording
            }
            converter.bitRate = bitRate
            let packets = AVAudioCompressedBuffer(
                format: format, packetCapacity: AVAudioPacketCount(packetsPerPage),
                maximumPacketSize: converter.maximumOutputPacketSize
            )

            try PrivateFiles.createFile(destination)
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            var file: OggOpusFile?
            var readError: (any Error)?
            while true {
                try Task.checkCancellation()
                var problem: NSError?
                let status = converter.convert(to: packets, error: &problem) { _, status in
                    do {
                        if input.framePosition < input.length { try input.read(into: pcm) } else { pcm.frameLength = 0 }
                    } catch {
                        readError = error
                        pcm.frameLength = 0
                    }
                    status.pointee = pcm.frameLength > 0 ? .haveData : .endOfStream
                    return pcm
                }
                if let error = readError ?? problem { throw error }
                // Only known once the converter has started.
                let skipped = Int(converter.primeInfo.leadingFrames) * 48_000 / Int(sampleRate)
                if file == nil { file = try OggOpusFile(output, skipping: skipped) }
                for index in 0..<Int(packets.packetCount) {
                    guard let packet = packets.packetDescriptions?[index] else { break }
                    let start = packets.data + Int(packet.mStartOffset)
                    try file?.add(Data(bytes: start, count: Int(packet.mDataByteSize)))
                }
                if status == .endOfStream || packets.packetCount == 0 {
                    let length = Double(input.length) / input.processingFormat.sampleRate * 48_000
                    try file?.finish(at: skipped + Int(length))
                    return
                }
            }
        } catch let error as CancellationError {
            throw error
        } catch {
            throw TranscriptionError.unreadableRecording
        }
    }

    /// `skipping` is how much silence the encoder puts first, which players leave out.
    private init(_ output: FileHandle, skipping: Int) throws {
        self.output = output
        var head = Data("OpusHead".utf8)
        head.append(contentsOf: [1, 1]) // Version and channels
        head.append(littleEndian: UInt16(skipping))
        head.append(littleEndian: UInt32(Self.sampleRate))
        head.append(contentsOf: [0, 0, 0]) // No gain, plain mono
        try writePage([head], flags: 2, position: 0)
        var tags = Data("OpusTags".utf8)
        tags.append(littleEndian: UInt32(0)) // No program name
        tags.append(littleEndian: UInt32(0)) // No comments
        try writePage([tags], flags: 0, position: 0)
    }

    private mutating func add(_ packet: Data) throws {
        // The last page is special, so one is only written once there is more to come.
        if waiting.count == Self.packetsPerPage { try writeWaiting(flags: 0, limit: .max) }
        waiting.append(packet)
    }

    private mutating func finish(at end: Int) throws { try writeWaiting(flags: 4, limit: end) }

    private mutating func writeWaiting(flags: UInt8, limit: Int) throws {
        samples += waiting.count * Self.samplesPerPacket
        try writePage(waiting, flags: flags, position: min(samples, limit))
        waiting = []
    }

    private mutating func writePage(_ packets: [Data], flags: UInt8, position: Int) throws {
        // A packet's length is a series of 255s and a smaller number. 24 kbit/s is far below the limit of a page.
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

private extension Data {
    mutating func append(littleEndian value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
