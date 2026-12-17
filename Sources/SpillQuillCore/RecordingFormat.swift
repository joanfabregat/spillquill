import Foundation

/// The kinds of audio files that the app records. The raw value is the file extension.
public enum RecordingFormat: String, CaseIterable, Sendable {
    /// Uncompressed, 16-bit. About 1.9 MB a minute.
    case wav
    /// AAC. About 240 kB a minute, so that an hour stays under every vendor's limit.
    case m4a
    /// Opus. About the same size as AAC.
    case ogg

    public init?(of url: URL) { self.init(rawValue: url.pathExtension.lowercased()) }

    /// Speech models listen at 16 kHz.
    var sampleRate: Double { self == .m4a ? 24_000 : 16_000 }
}

extension Vendor {
    /// What this vendor reads without a conversion. Recordings are written like this from the first second on.
    public var recordingFormat: RecordingFormat {
        switch self {
        case .openAI, .google: .m4a
        // MAI-Transcribe does not list AAC.
        case .microsoft: .ogg
        // Works on plain samples, and the file never leaves this Mac.
        case .parakeet: .wav
        }
    }
}
