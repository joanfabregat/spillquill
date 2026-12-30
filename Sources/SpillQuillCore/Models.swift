import Foundation

/// A finished dictation, after replacements were applied.
public struct Transcript: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let createdAt: Date
    /// Who transcribed it. Nil in transcripts saved before this was kept.
    public let vendor: Vendor?
    /// The dictations that make up the text when more was added to it later, in order. Nil for a single one.
    public let parts: [String]?
    /// Where it was dictated, when that was not this device's own app. Nil in transcripts saved before this was kept.
    public let device: Device?
    /// The text before `TextCorrector` changed it. Nil when it did not.
    public let original: String?

    /// Another device that hands its texts to this one.
    public enum Device: String, Codable, Sendable {
        case watch
    }

    public init(
        id: UUID = UUID(), text: String, createdAt: Date = Date(), vendor: Vendor? = nil, device: Device? = nil,
        original: String? = nil
    ) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.vendor = vendor
        self.device = device
        self.original = original
        parts = nil
    }

    /// A text made of several dictations, joined with a space.
    public init(
        id: UUID = UUID(), parts: [String], createdAt: Date = Date(), vendor: Vendor? = nil, device: Device? = nil,
        original: String? = nil
    ) {
        self.id = id
        self.device = device
        self.original = original
        let parts = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        text = parts.joined(separator: " ")
        self.createdAt = createdAt
        self.vendor = vendor
        self.parts = parts.count > 1 ? parts : nil
    }

    /// Each dictation in the text; a single one for most transcripts.
    public var pieces: [String] { parts ?? [text] }
}

/// An audio file on disk that has not been turned into a transcript yet.
public struct Recording: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let url: URL
    public let createdAt: Date

    public init(id: UUID = UUID(), url: URL, createdAt: Date = Date()) {
        self.id = id
        self.url = url
        self.createdAt = createdAt
    }
}

/// Text to fix after transcription: what the app tends to hear, and what the user wants.
public struct Replacement: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var heard: String
    public var wanted: String

    public init(id: UUID = UUID(), heard: String, wanted: String) {
        self.id = id
        self.heard = heard
        self.wanted = wanted
    }
}

/// Hints sent with a recording.
public struct TranscriptionOptions: Equatable, Sendable {
    /// ISO 639-1 codes. Empty means automatic detection.
    public var languages: [String]
    public var keywords: [String]
    /// Only for the local model. The online ones decide this themselves.
    public var leavesOutFillers: Bool

    public init(languages: [String] = [], keywords: [String] = [], leavesOutFillers: Bool = true) {
        self.languages = languages
        self.keywords = keywords
        self.leavesOutFillers = leavesOutFillers
    }
}
