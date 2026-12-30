import Foundation
import Observation

/// The latest transcripts, newest first, kept across restarts.
@MainActor
@Observable
public final class HistoryStore {
    /// The choices offered for how many transcripts to keep.
    public nonisolated static let limits = [5, 10, 25, 50, 100]
    public nonisolated static let defaultLimit = 5
    public private(set) var transcripts: [Transcript] = []
    public private(set) var limit: Int

    private let directory: URL
    private var file: URL { directory.appending(path: "history.json") }

    /// Creates the directory if needed. A missing or damaged file means an empty history, never a crash.
    public init(directory: URL, limit: Int = HistoryStore.defaultLimit) {
        self.directory = directory
        self.limit = max(1, limit)
        // If this fails, `add` tries again and reports the problem.
        try? PrivateFiles.createDirectory(directory)
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([Transcript].self, from: data) {
            transcripts = Array(saved.prefix(self.limit))
        }
    }

    /// Keeps the transcript in memory even if writing to disk throws.
    public func add(_ transcript: Transcript) throws {
        transcripts = Array(([transcript] + transcripts).prefix(limit))
        try PrivateFiles.createDirectory(directory)
        try PrivateFiles.replace(file, with: JSONEncoder().encode(transcripts))
    }

    /// Adds the text of one transcript to the end of another, as one dictation continued later, and forgets the
    /// first. The other keeps its place and its time. Does nothing if either is gone, for example after clearing.
    public func append(_ added: Transcript.ID, to target: Transcript.ID) throws {
        guard added != target,
              let addedIndex = transcripts.firstIndex(where: { $0.id == added }),
              let targetIndex = transcripts.firstIndex(where: { $0.id == target }) else { return }
        let old = transcripts[targetIndex], new = transcripts[addedIndex]
        let wasCorrected = old.original != nil || new.original != nil
        transcripts[targetIndex] = Transcript(
            id: old.id, parts: old.pieces + new.pieces, createdAt: old.createdAt, vendor: old.vendor,
            original: wasCorrected
                ? [old, new].map { $0.original ?? $0.text }.filter { !$0.isEmpty }.joined(separator: " ")
                : nil
        )
        transcripts.remove(at: addedIndex)
        try PrivateFiles.createDirectory(directory)
        try PrivateFiles.replace(file, with: JSONEncoder().encode(transcripts))
    }

    /// Fewer than before deletes the oldest ones at once.
    public func setLimit(_ limit: Int) throws {
        self.limit = max(1, limit)
        guard transcripts.count > self.limit else { return }
        transcripts = Array(transcripts.prefix(self.limit))
        try PrivateFiles.createDirectory(directory)
        try PrivateFiles.replace(file, with: JSONEncoder().encode(transcripts))
    }

    /// Puts the transcript in place of the one with its id, or first if that one is gone.
    public func replace(_ transcript: Transcript) throws {
        if let index = transcripts.firstIndex(where: { $0.id == transcript.id }) {
            transcripts[index] = transcript
        } else {
            transcripts = Array(([transcript] + transcripts).prefix(limit))
        }
        try save()
    }

    public func remove(_ id: Transcript.ID) throws {
        guard transcripts.contains(where: { $0.id == id }) else { return }
        transcripts.removeAll { $0.id == id }
        try save()
    }

    private func save() throws {
        try PrivateFiles.createDirectory(directory)
        try PrivateFiles.replace(file, with: JSONEncoder().encode(transcripts))
    }

    public func clear() throws {
        // Deleting works even when the disk is full. If it fails, the list still shows what is on disk.
        try PrivateFiles.delete(file)
        transcripts = []
    }
}
