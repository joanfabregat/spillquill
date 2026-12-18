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
    /// Only for Microsoft, which can replace swear words with asterisks. The others always write what was said.
    public var hidesSwearWords: Bool

    public init(
        languages: [String] = [], keywords: [String] = [], leavesOutFillers: Bool = true, hidesSwearWords: Bool = false
    ) {
        self.languages = languages
        self.keywords = keywords
        self.leavesOutFillers = leavesOutFillers
        self.hidesSwearWords = hidesSwearWords
    }
}
