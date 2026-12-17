import AVFoundation
import Foundation
import Testing
@testable import SpillQuillCore

@MainActor
struct UsageStoreTests {
    private let temporary: TemporaryDirectory
    private let zone = TimeZone(identifier: "America/Los_Angeles")!
    /// Wednesday, December 16, 2026, 14:30 in California.
    private let now = Date(timeIntervalSince1970: 1_797_460_200)
    private var directory: URL { temporary.url.appending(path: "statistics") }

    init() throws {
        temporary = try TemporaryDirectory()
    }

    @Test func addsUpEachHourAndServiceAcrossRestarts() throws {
        let store = UsageStore(directory: directory)
        try store.add(words: 10, seconds: 4, vendor: .microsoft, at: now, in: zone)
        try store.add(words: 5, seconds: 2, vendor: .microsoft, at: now + 60, in: zone)
        try store.add(words: 7, seconds: 3, vendor: .parakeet, at: now, in: zone)
        let expected = [
            Usage(day: "2026-12-16", hour: 14, vendor: .microsoft, words: 15, seconds: 6),
            Usage(day: "2026-12-16", hour: 14, vendor: .parakeet, words: 7, seconds: 3),
        ]
        #expect(store.entries == expected)
        #expect(UsageStore(directory: directory).entries == expected)
        #expect(try permissions(of: directory.appending(path: "usage.json")) == 0o600)
    }

    @Test func keepsOnlyTheTotalOfEarlierDays() throws {
        let store = UsageStore(directory: directory)
        try store.add(words: 10, seconds: 4, vendor: .microsoft, at: now, in: zone)
        try store.add(words: 5, seconds: 2, vendor: .microsoft, at: now + 2 * 3600, in: zone)
        try store.add(words: 1, seconds: 1, vendor: .microsoft, at: now + 24 * 3600, in: zone)
        #expect(store.entries == [
            Usage(day: "2026-12-16", hour: nil, vendor: .microsoft, words: 15, seconds: 6),
            Usage(day: "2026-12-17", hour: 14, vendor: .microsoft, words: 1, seconds: 1),
        ])
    }

    @Test func clearLeavesNothingBehind() throws {
        let store = UsageStore(directory: directory)
        try store.add(words: 10, seconds: 4, vendor: .google, at: now, in: zone)
        try store.clear()
        #expect(store.entries.isEmpty)
        #expect(UsageStore(directory: directory).entries.isEmpty)
    }

    @Test(arguments: [("Hello, it's me.", 3), ("C'est déjà fini ?", 3), ("", 0), ("...", 0)])
    func countsWords(_ text: String, _ count: Int) {
        #expect(UsageStore.words(in: text) == count)
    }

    @Test func countsWordsWithoutSpaces() {
        #expect(UsageStore.words(in: "今日は天気がいいです") > 2)
    }

    @Test func measuresAudio() throws {
        let url = temporary.url.appending(path: "audio.m4a")
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 24_000, AVNumberOfChannelsKey: 1,
        ])
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 48_000)!
        buffer.frameLength = 48_000
        try file.write(from: buffer)
        file.close()
        #expect(abs(UsageStore.seconds(ofAudioAt: url) - 2) < 0.1)
        #expect(UsageStore.seconds(ofAudioAt: try temporary.file("broken.m4a")) == 0)
    }
}
