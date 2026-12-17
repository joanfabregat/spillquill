import Foundation
import SpillQuillCore

/// One line of the history: a dictation that worked, or one that still has to be transcribed.
enum TranscriptEntry: Identifiable, Equatable {
    case transcript(Transcript)
    case failed(Recording)

    var id: UUID {
        switch self {
        case .transcript(let transcript): transcript.id
        case .failed(let recording): recording.id
        }
    }

    var createdAt: Date {
        switch self {
        case .transcript(let transcript): transcript.createdAt
        case .failed(let recording): recording.createdAt
        }
    }

    /// How many the menu shows. The window has all of them.
    static let menuLimit = 5

    /// Newest first.
    static func list(_ transcripts: [Transcript], failed: [Recording]) -> [TranscriptEntry] {
        (transcripts.map(Self.transcript) + failed.map(Self.failed)).sorted { $0.createdAt > $1.createdAt }
    }
}
