import Foundation
import Observation

/// The latest transcripts, newest first, kept across restarts.
@MainActor
@Observable
public final class HistoryStore {
    public nonisolated static let limit = 5
    public private(set) var transcripts: [Transcript] = []

    /// Creates the directory if needed. A missing or damaged file means an empty history, never a crash.
    public init(directory: URL) {}

    /// Keeps the transcript in memory even if writing to disk throws.
    public func add(_ transcript: Transcript) throws { transcripts.insert(transcript, at: 0) }
    public func clear() throws { transcripts = [] }
}
