import AVFoundation

/// Writes speech to disk in its final format while it is being recorded. Not for use on several threads at once.
public final class RecordingFile {
    private enum Target {
        case system(AVAudioFile)
        case opus(OggOpusFile)
    }

    /// What `write` takes.
    public let inputFormat: AVAudioFormat
    private let target: Target

    /// The file extension decides about the format.
    public init(_ url: URL) throws {
        guard let format = RecordingFormat(of: url) else { throw CocoaError(.fileWriteUnsupportedScheme) }
        var settings: [String: Any] = [AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: 1]
        switch format {
        case .wav:
            settings[AVFormatIDKey] = Int(kAudioFormatLinearPCM)
            settings[AVLinearPCMBitDepthKey] = 16
            settings[AVLinearPCMIsFloatKey] = false
            settings[AVLinearPCMIsBigEndianKey] = false
        case .m4a:
            settings[AVFormatIDKey] = Int(kAudioFormatMPEG4AAC)
            settings[AVEncoderBitRateKey] = 32_000
        case .ogg:
            let file = try OggOpusFile(url)
            target = .opus(file)
            inputFormat = file.inputFormat
            return
        }
        try PrivateFiles.createFile(url)
        let file = try AVAudioFile(forWriting: url, settings: settings)
        target = .system(file)
        inputFormat = file.processingFormat
    }

    public func write(_ audio: AVAudioPCMBuffer) throws {
        switch target {
        case .system(let file): try file.write(from: audio)
        case .opus(let file): try file.write(audio)
        }
    }

    /// Nothing can be written afterwards.
    public func close() throws {
        switch target {
        case .system(let file): file.close()
        case .opus(let file): try file.close()
        }
    }

    /// In seconds. Zero for a file that cannot be read.
    public static func length(of url: URL) -> TimeInterval {
        if RecordingFormat(of: url) == .ogg { return OggOpusFile.length(of: url) }
        guard let file = try? AVAudioFile(forReading: url), file.fileFormat.sampleRate > 0 else { return 0 }
        return Double(file.length) / file.fileFormat.sampleRate
    }

    /// For a recording that goes to another vendor than the one it was made for.
    static func convert(_ source: URL, to destination: URL) throws {
        do {
            let output = try RecordingFile(destination)
            if RecordingFormat(of: source) == .ogg {
                try OggOpusFile.read(source, as: output.inputFormat) { converter, next in
                    try output.write(from: converter) { _ in try next() }
                }
            } else {
                let input = try AVAudioFile(forReading: source)
                guard let converter = AVAudioConverter(from: input.processingFormat, to: output.inputFormat) else {
                    throw TranscriptionError.unreadableRecording
                }
                try output.write(from: converter) { count in
                    guard input.framePosition < input.length else { return nil }
                    let audio = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: count)
                    if let audio { try input.read(into: audio, frameCount: count) }
                    return audio
                }
            }
            try output.close()
        } catch let error as CancellationError {
            throw error
        } catch {
            throw TranscriptionError.unreadableRecording
        }
    }

    /// Writes everything that comes out of the converter, until `next` has nothing more to put in.
    private func write(
        from converter: AVAudioConverter, next: (AVAudioPacketCount) throws -> AVAudioBuffer?
    ) throws {
        while true {
            try Task.checkCancellation()
            guard let audio = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: 1 << 14) else {
                throw TranscriptionError.unreadableRecording
            }
            let status = try converter.fill(audio, next: next)
            if audio.frameLength > 0 { try write(audio) }
            if status == .endOfStream || audio.frameLength == 0 { return }
        }
    }
}

extension AVAudioConverter {
    /// `convert`, for input that can fail. Nil from `next` means that there is no more.
    func fill(_ output: AVAudioBuffer, next: (AVAudioPacketCount) throws -> AVAudioBuffer?) throws
        -> AVAudioConverterOutputStatus {
        var failure: (any Error)?
        var problem: NSError?
        let status = withoutActuallyEscaping(next) { next in
            convert(to: output, error: &problem) { count, status in
                do {
                    if let input = try next(count) {
                        status.pointee = .haveData
                        return input
                    }
                } catch {
                    failure = error
                }
                status.pointee = .endOfStream
                return nil
            }
        }
        if let error = failure ?? problem { throw error }
        return status
    }
}
