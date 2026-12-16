import Foundation

/// A finished dictation, after replacements were applied.
public struct Transcript: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let createdAt: Date

    public init(id: UUID = UUID(), text: String, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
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

/// Text to fix after transcription: what OpenAI tends to hear, and what the user wants.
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

/// Hints sent to OpenAI with a recording.
public struct TranscriptionOptions: Equatable, Sendable {
    /// ISO 639-1 codes. Empty means automatic detection.
    public var languages: [String]
    public var keywords: [String]

    public init(languages: [String] = [], keywords: [String] = []) {
        self.languages = languages
        self.keywords = keywords
    }
}
