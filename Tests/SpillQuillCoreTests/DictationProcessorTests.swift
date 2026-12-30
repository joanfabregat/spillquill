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

    private func correcting(_ text: String, _ answer: @escaping @Sendable () async throws -> String) async throws -> Transcript {
        try await DictationProcessor(
            transcriber: FakeTranscriber { text }, settings: settings, history: history, recordings: recordings,
            usage: usage, vendor: { .microsoft }, corrector: TextCorrector(model: FakeTextModel(answer))
        ).process(recording)
    }

    @Test func correctsTheTextAndKeepsTheOriginal() async throws {
        settings.setCorrectsText(true)
        let transcript = try await correcting("On Tuesday, no, Wednesday.") { "On Wednesday." }
        #expect(transcript.text == "On Wednesday.")
        #expect(transcript.original == "On Tuesday, no, Wednesday.")
        #expect(transcript.vendor == .microsoft)
        #expect(history.transcripts == [transcript])
        #expect(!audioExists)
        // What was said, not what was left of it.
        #expect(usage.entries.map(\.words) == [4])
    }

    @Test func correctsNothingUntilTurnedOn() async throws {
        let transcript = try await correcting("He go home.") { "He goes home." }
        #expect(transcript.text == "He go home.")
        #expect(transcript.original == nil)
    }

    @Test func leavesOtherLanguagesAlone() async throws {
        settings.setCorrectsText(true)
        let transcript = try await correcting("Ich habe ins Kino gegangen.") { "Je suis allé au cinéma." }
        #expect(transcript.text == "Ich habe ins Kino gegangen.")
        #expect(transcript.original == nil)
    }

    @Test func usesTheOriginalWhenTheUserDoesNotWait() async throws {
        settings.setCorrectsText(true)
        let processor = DictationProcessor(
            transcriber: FakeTranscriber { "He go home." }, settings: settings, history: history, recordings: recordings,
            usage: usage, vendor: { .microsoft }, corrector: TextCorrector(model: FakeTextModel {
                try await Task.sleep(for: .seconds(20))
                return "He goes home."
            })
        )
        var isCorrecting = false
        let task = Task { try await processor.process(recording) { isCorrecting = true } }
        while !isCorrecting { try await Task.sleep(for: .milliseconds(1)) }
        processor.skipCorrection()
        let transcript = try await task.value
        #expect(transcript.text == "He go home.")
        #expect(history.transcripts == [transcript])
        #expect(!audioExists)
    }

    @Test func aFailedCorrectionLosesNothing() async throws {
        settings.setCorrectsText(true)
        let transcript = try await correcting("He go home.") { throw CocoaError(.fileNoSuchFile) }
        #expect(transcript.text == "He go home.")
        #expect(transcript.original == nil)
        #expect(history.transcripts == [transcript])
        #expect(recordings.pending.isEmpty)
    }

    @Test func savesTheTextBeforeCorrectingIt() async throws {
        settings.setCorrectsText(true)
        let history = history
        let transcript = try await correcting("He go home.") {
            await MainActor.run {
                #expect(history.transcripts.map(\.text) == ["He go home."])
                try? history.clear()
            }
            return "He goes home."
        }
        #expect(transcript.text == "He goes home.")
        // Cleared by the user in the meantime, so it does not come back.
        #expect(history.transcripts.isEmpty)
    }
}
