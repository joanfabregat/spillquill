import Foundation
import Observation

/// The latest transcripts, newest first, kept across restarts.
@MainActor
@Observable
public final class HistoryStore {
    public nonisolated static let limit = 5
    public private(set) var transcripts: [Transcript] = []

    private let directory: URL
    private var file: URL { directory.appending(path: "history.json") }

    /// Creates the directory if needed. A missing or damaged file means an empty history, never a crash.
    public init(directory: URL) {
        self.directory = directory
        // If this fails, `add` tries again and reports the problem.
        try? PrivateFiles.createDirectory(directory)
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([Transcript].self, from: data) {
            transcripts = Array(saved.prefix(Self.limit))
        }
    }

    /// Keeps the transcript in memory even if writing to disk throws.
    public func add(_ transcript: Transcript) throws {
        transcripts = Array(([transcript] + transcripts).prefix(Self.limit))
        try PrivateFiles.createDirectory(directory)
        try PrivateFiles.replace(file, with: JSONEncoder().encode(transcripts))
    }

    public func clear() throws {
        // Deleting works even when the disk is full. If it fails, the list still shows what is on disk.
        try PrivateFiles.delete(file)
        transcripts = []
    }
}
