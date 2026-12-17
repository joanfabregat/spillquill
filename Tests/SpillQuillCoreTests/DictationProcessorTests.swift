import Foundation
import Testing
@testable import SpillQuillCore

@MainActor
struct DictationProcessorTests {
    private let temporary: TemporaryDirectory
    private let storage: TemporaryDefaults
    private let settings: AppSettings
    private let history: HistoryStore
    private let recordings: RecordingStore
    private let usage: UsageStore
    private let recording: Recording

    init() throws {
        temporary = try TemporaryDirectory()
        storage = try TemporaryDefaults()
        settings = AppSettings(defaults: storage.defaults)
        history = HistoryStore(directory: temporary.url.appending(path: "history"))
        recordings = RecordingStore(directory: temporary.url.appending(path: "recordings"))
        usage = UsageStore(directory: temporary.url.appending(path: "statistics"))
        recording = try recordings.makeRecording(.m4a)
        try Data("audio".utf8).write(to: recording.url)
    }

    private var audioExists: Bool { FileManager.default.fileExists(atPath: recording.url.path) }

    private func processor(
        history: HistoryStore? = nil, _ result: @escaping @Sendable () async throws -> String
    ) -> DictationProcessor {
        DictationProcessor(
            transcriber: FakeTranscriber(result: result), settings: settings, history: history ?? self.history,
            recordings: recordings, usage: usage, vendor: { .microsoft }
        )
    }

    @Test func savesTheCorrectedTextThenDeletesTheAudio() async throws {
        try settings.saveReplacement(Replacement(heard: "spill quill", wanted: "SpillQuill"))
        let url = recording.url
        let transcript = try await processor {
            #expect(FileManager.default.fileExists(atPath: url.path))
            return " Hello spill quill.\n"
        }.process(recording)
        #expect(transcript.text == "Hello SpillQuill.")
        #expect(history.transcripts == [transcript])
        #expect(!audioExists)
        #expect(recordings.pending.isEmpty)
    }

    @Test func keepsTheAudioUntilARetryWorks() async throws {
        await #expect(throws: TranscriptionError.noNetwork) {
            try await processor { throw TranscriptionError.noNetwork }.process(recording)
        }
        #expect(recordings.pending == [recording])
        #expect(audioExists)
        #expect(history.transcripts.isEmpty)
        #expect(usage.entries.isEmpty)

        _ = try await processor { "Hello" }.process(recording)
        #expect(recordings.pending.isEmpty)
        #expect(!audioExists)
        #expect(history.transcripts.count == 1)
        #expect(usage.entries.map(\.words) == [1])
        #expect(usage.entries.map(\.vendor) == [.microsoft])
    }

    @Test(.timeLimit(.minutes(1))) func keepsTheAudioWhenCancelled() async throws {
        // One transcriber notices the cancellation, the other finishes anyway.
        let results: [@Sendable () async throws -> String] = [
            { try await Task.sleep(for: .seconds(600)); return "late" },
            { try? await Task.sleep(for: .seconds(600)); return "late" },
        ]
        for result in results {
            let processor = processor(result)
            let recording = recording
            let task = Task { try await processor.process(recording) }
            await Task.yield()
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(recordings.pending == [recording])
            #expect(audioExists)
            #expect(history.transcripts.isEmpty)
        }
    }

    @Test func keepsTheAudioAndTheTextWhenSavingFails() async throws {
        // A file where the history directory should be.
        let broken = HistoryStore(directory: try temporary.file("blocked"))
        await #expect(throws: (any Error).self) {
            try await processor(history: broken) { "Hello" }.process(recording)
        }
        #expect(broken.transcripts.map(\.text) == ["Hello"])
        #expect(recordings.pending == [recording])
        #expect(audioExists)
    }

    @Test func blankAfterReplacementsIsNoSpeech() async throws {
        try settings.saveReplacement(Replacement(heard: "um", wanted: ""))
        await #expect(throws: TranscriptionError.noSpeech) {
            try await processor { "Um um" }.process(recording)
        }
        #expect(history.transcripts.isEmpty)
        #expect(recordings.pending == [recording])
    }
}
