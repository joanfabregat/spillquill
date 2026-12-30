import Foundation
import Testing
@testable import SpillQuillCore

@MainActor
struct HistoryStoreTests {
    private let temporary: TemporaryDirectory
    private var directory: URL { temporary.url.appending(path: "data") }
    private var file: URL { directory.appending(path: "history.json") }

    init() throws {
        temporary = try TemporaryDirectory()
    }

    @Test func keepsTheLatestFiveAcrossRestarts() throws {
        let history = HistoryStore(directory: directory)
        for number in 1...7 { try history.add(Transcript(text: "\(number)")) }
        #expect(history.transcripts.map(\.text) == ["7", "6", "5", "4", "3"])
        #expect(HistoryStore(directory: directory).transcripts == history.transcripts)
        #expect(try !String(contentsOf: file, encoding: .utf8).contains(#""text":"2""#))
    }

    @Test func keepsAsManyAsTheUserChose() throws {
        let history = HistoryStore(directory: directory, limit: 10)
        for number in 1...12 { try history.add(Transcript(text: "\(number)")) }
        #expect(history.transcripts.count == 10)
        try history.setLimit(5)
        #expect(history.transcripts.map(\.text) == ["12", "11", "10", "9", "8"])
        #expect(HistoryStore(directory: directory, limit: 10).transcripts.count == 5)
        try history.setLimit(25)
        try history.add(Transcript(text: "13"))
        #expect(history.transcripts.count == 6)
    }

    @Test func replacesInPlaceAndRemovesAcrossRestarts() throws {
        let history = HistoryStore(directory: directory)
        let first = Transcript(text: "one")
        try history.add(first)
        try history.add(Transcript(text: "two"))
        try history.replace(Transcript(id: first.id, parts: ["one", " more "], createdAt: first.createdAt))
        #expect(history.transcripts.map(\.text) == ["two", "one more"])
        #expect(history.transcripts[1].pieces == ["one", "more"])
        try history.remove(history.transcripts[0].id)
        #expect(HistoryStore(directory: directory).transcripts == history.transcripts)
        #expect(history.transcripts.map(\.text) == ["one more"])
    }

    @Test func readsTranscriptsSavedWithoutParts() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"[{"id":"7B1C3E1A-0C55-4C5B-9D8A-2B0C6F0E9A11","text":"old","createdAt":0}]"#.utf8).write(to: file)
        #expect(HistoryStore(directory: directory).transcripts.first?.pieces == ["old"])
    }

    @Test func addsMoreToAnEarlierTranscript() throws {
        let history = HistoryStore(directory: directory)
        let first = Transcript(text: "Buy milk.", createdAt: Date(timeIntervalSince1970: 100))
        try history.add(first)
        try history.add(Transcript(text: "Call Sam."))
        let more = Transcript(text: "And bread.")
        try history.add(more)
        try history.append(more.id, to: first.id)
        #expect(history.transcripts.map(\.text) == ["Call Sam.", "Buy milk. And bread."])
        #expect(history.transcripts[1].id == first.id)
        #expect(history.transcripts[1].createdAt == first.createdAt)
        #expect(history.transcripts[1].pieces == ["Buy milk.", "And bread."])
        #expect(HistoryStore(directory: directory).transcripts == history.transcripts)
        // Gone in the meantime: nothing changes.
        try history.append(UUID(), to: first.id)
        #expect(history.transcripts.count == 2)
    }

    @Test func keepsTheOriginalWhenMoreIsAdded() throws {
        let history = HistoryStore(directory: directory)
        let first = Transcript(text: "Buy milk.")
        let more = Transcript(text: "And bread.", original: "And cake, no, bread.")
        try history.add(first)
        try history.add(more)
        try history.append(more.id, to: first.id)
        #expect(history.transcripts.map(\.text) == ["Buy milk. And bread."])
        #expect(history.transcripts.map(\.original) == ["Buy milk. And cake, no, bread."])
        #expect(HistoryStore(directory: directory).transcripts == history.transcripts)
    }

    @Test func onlyTheUserCanOpenTheFiles() throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755]
        )
        let history = HistoryStore(directory: directory)
        try history.add(Transcript(text: "one"))
        try history.add(Transcript(text: "two"))
        #expect(try permissions(of: directory) == 0o700)
        #expect(try permissions(of: file) == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["history.json"])
    }

    @Test func damagedFileMeansEmptyHistory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("[{".utf8).write(to: file)
        let history = HistoryStore(directory: directory)
        #expect(history.transcripts.isEmpty)
        try history.add(Transcript(text: "new"))
        #expect(HistoryStore(directory: directory).transcripts.map(\.text) == ["new"])
    }

    @Test func clearLeavesNoTextBehind() throws {
        let history = HistoryStore(directory: directory)
        try history.clear()
        try history.add(Transcript(text: "secret"))
        // As left by a crash while saving.
        try Data("secret".utf8).write(to: file.appendingPathExtension("tmp"))
        try history.clear()
        #expect(history.transcripts.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
        #expect(HistoryStore(directory: directory).transcripts.isEmpty)
    }

    @Test func keepsTheTranscriptInMemoryWhenTheDiskFails() throws {
        // A file where the directory should be.
        let history = HistoryStore(directory: try temporary.file("blocked"))
        #expect(throws: (any Error).self) { try history.add(Transcript(text: "kept")) }
        #expect(history.transcripts.map(\.text) == ["kept"])
    }
}

@MainActor
struct RecordingStoreTests {
    private let temporary: TemporaryDirectory
    private var directory: URL { temporary.url.appending(path: "recordings") }

    init() throws {
        temporary = try TemporaryDirectory()
    }

    private func record(in store: RecordingStore, createdAt: Date = Date()) throws -> Recording {
        let made = try store.makeRecording(.m4a)
        try Data("audio".utf8).write(to: made.url)
        try FileManager.default.setAttributes([.creationDate: createdAt], ofItemAtPath: made.url.path)
        return Recording(id: made.id, url: made.url, createdAt: createdAt)
    }

    @Test func reservesUniquePrivatePaths() throws {
        let store = RecordingStore(directory: directory)
        try FileManager.default.removeItem(at: directory)
        let recordings = try (0..<50).map { _ in try store.makeRecording(.m4a) }
        #expect(Set(recordings.map(\.url)).count == 50)
        #expect(recordings.allSatisfy { $0.url.pathExtension == "m4a" })
        #expect(recordings.allSatisfy { !FileManager.default.fileExists(atPath: $0.url.path) })
        #expect(store.pending.isEmpty)
        #expect(try permissions(of: directory) == 0o700)
    }

    @Test func keepsOnceAndNewestFirst() throws {
        let store = RecordingStore(directory: directory)
        let new = try record(in: store, createdAt: Date(timeIntervalSince1970: 2_000))
        let old = try record(in: store, createdAt: Date(timeIntervalSince1970: 1_000))
        for recording in [new, old, new, old] { store.keepForRetry(recording) }
        store.keepForRetry(try store.makeRecording(.m4a)) // Nothing was recorded.
        #expect(store.pending == [new, old])
    }

    @Test func discardDeletesTheAudio() throws {
        let store = RecordingStore(directory: directory)
        let recording = try record(in: store)
        store.keepForRetry(recording)
        store.discard(recording)
        store.discard(recording)
        #expect(store.pending.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: recording.url.path))
    }

    @Test func failedAudioGoesAnHourAfterTheLastAttempt() throws {
        let store = RecordingStore(directory: directory)
        // It took longer than an hour to record, which must not count.
        let recording = try record(in: store, createdAt: Date(timeIntervalSinceNow: -5_000))
        store.keepForRetry(recording)
        store.discardExpired()
        #expect(store.pending == [recording])

        func lastUsed(_ seconds: TimeInterval) throws {
            let date = Date(timeIntervalSinceNow: -seconds)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: recording.url.path)
        }
        try lastUsed(3_500)
        store.discardExpired()
        #expect(store.pending == [recording])

        try lastUsed(3_700)
        store.keepForRetry(recording) // Another attempt that failed.
        store.discardExpired()
        #expect(store.pending == [recording])

        // The same after the app was closed in between.
        try lastUsed(3_700)
        let reopened = RecordingStore(directory: directory)
        #expect(reopened.pending.count == 1)
        reopened.discardExpired()
        #expect(reopened.pending.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: recording.url.path))
    }

    @Test func expiresOnlyTheChosenRecordings() throws {
        let store = RecordingStore(directory: directory)
        let chosen = try record(in: store)
        let other = try record(in: store)
        for recording in [chosen, other] {
            store.keepForRetry(recording)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -3_700)], ofItemAtPath: recording.url.path
            )
        }
        store.discardExpired(now: Date()) { $0.id == chosen.id }
        #expect(store.pending == [other])
    }

    @Test func oldRecordingsGoHoweverRecentlyTried() throws {
        let store = RecordingStore(directory: directory)
        let old = try record(in: store, createdAt: Date(timeIntervalSinceNow: -90_000))
        let young = try record(in: store, createdAt: Date(timeIntervalSinceNow: -80_000))
        let kept = try record(in: store, createdAt: Date(timeIntervalSinceNow: -95_000))
        for recording in [old, young, kept] { store.keepForRetry(recording) }
        store.discard(olderThan: 86_400, now: Date()) { $0.id != kept.id }
        #expect(store.pending == [young, kept])
        #expect(!FileManager.default.fileExists(atPath: old.url.path))
    }

    @Test func findsLeftovers() throws {
        let earlier = RecordingStore(directory: directory)
        let old = try record(in: earlier, createdAt: Date(timeIntervalSince1970: 1_000))
        let new = try record(in: earlier, createdAt: Date(timeIntervalSince1970: 2_000))
        let empty = try earlier.makeRecording(.m4a).url
        let foreign = ["notes.m4a", "\(UUID().uuidString).txt", "empty.m4a"].map { directory.appending(path: $0) }
        for url in [empty, foreign[2]] { try Data().write(to: url) }
        for url in foreign[..<2] { try Data("other".utf8).write(to: url) }

        #expect(RecordingStore(directory: directory).pending == [new, old])
        #expect(!FileManager.default.fileExists(atPath: empty.path))
        #expect(foreign.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }
}
