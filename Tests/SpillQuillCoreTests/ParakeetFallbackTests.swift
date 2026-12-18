import Foundation
import Testing
@testable import SpillQuillCore

@MainActor
struct ParakeetFallbackTests {
    private let storage: TemporaryDefaults
    private let files: TemporaryDirectory
    private let recording: URL

    init() throws {
        storage = try TemporaryDefaults()
        files = try TemporaryDirectory()
        recording = files.url.appending(path: "dictation.m4a")
        try writeTone(to: recording, seconds: 0.5)
    }

    private func transcriber(
        ready: Set<Vendor> = [.openAI, .parakeet], online: @escaping @Sendable () async throws -> String
    ) -> (ChosenVendorTranscriber, ParakeetFallback) {
        let choice = VendorChoice(ready: ready, defaults: storage.defaults)
        choice.select(.openAI)
        let fallback = ParakeetFallback(choice: choice)
        let transcriber = ChosenVendorTranscriber(
            choice: choice,
            transcribers: [.openAI: FakeTranscriber(result: online), .parakeet: FakeTranscriber { "from Parakeet" }],
            fallback: fallback, temporaryDirectory: files.url
        )
        return (transcriber, fallback)
    }

    private func transcribe(_ transcriber: ChosenVendorTranscriber) async throws -> Transcription {
        try await transcriber.transcription(fileAt: recording, options: .init())
    }

    @Test(arguments: [TranscriptionError.noNetwork, .timedOut])
    func transcribesAgainOnThisMacWhenTheVendorCannotBeReached(reason: TranscriptionError) async throws {
        let (transcriber, _) = transcriber { throw reason }
        #expect(try await transcribe(transcriber) == Transcription(text: "from Parakeet", vendor: .parakeet))
        // Only the converted copy was made for Parakeet, and it is gone again.
        #expect(files.contents == ["dictation.m4a"])
    }

    @Test(arguments: [
        TranscriptionError.invalidAPIKey, .noCredit, .rateLimited, .requestRejected, .serverProblem(status: 503),
        .noSpeech,
    ])
    func keepsEveryOtherError(reason: TranscriptionError) async {
        let (transcriber, _) = transcriber { throw reason }
        await #expect(throws: VendorError(vendor: .openAI, reason: reason)) { try await transcribe(transcriber) }
    }

    @Test func needsParakeetToBeReady() async {
        let (transcriber, fallback) = transcriber(ready: [.openAI]) { throw TranscriptionError.noNetwork }
        fallback.isOnline = false
        #expect(!fallback.isActive)
        await #expect(throws: VendorError(vendor: .openAI, reason: .noNetwork)) { try await transcribe(transcriber) }
    }

    @Test func goesStraightToParakeetWithoutAConnection() async throws {
        let (transcriber, fallback) = transcriber {
            Issue.record("Nothing should be sent without a connection.")
            return "from OpenAI"
        }
        fallback.isOnline = false
        #expect(fallback.isActive)
        #expect(fallback.replaceable == .openAI)
        #expect(try await transcribe(transcriber).vendor == .parakeet)
    }

    @Test func stopsAsSoonAsTheConnectionIsBack() async throws {
        let (transcriber, fallback) = transcriber { "from OpenAI" }
        var changes = 0
        fallback.onChange = { changes += 1 }
        fallback.isOnline = false
        fallback.isOnline = true
        fallback.isOnline = true
        #expect(changes == 2)
        #expect(try await transcribe(transcriber) == Transcription(text: "from OpenAI", vendor: .openAI))
    }

    @Test func neverStandsInForParakeetItself() async throws {
        let choice = VendorChoice(ready: [.openAI, .parakeet], defaults: storage.defaults)
        choice.select(.parakeet)
        let fallback = ParakeetFallback(choice: choice)
        fallback.isOnline = false
        #expect(!fallback.isActive)
        #expect(fallback.replaceable == nil)
    }

    @Test func savesWhoReallyTranscribed() async throws {
        let (transcriber, _) = transcriber { throw TranscriptionError.noNetwork }
        let settings = AppSettings(defaults: storage.defaults)
        let history = HistoryStore(directory: files.url.appending(path: "history"))
        let recordings = RecordingStore(directory: files.url.appending(path: "recordings"))
        let usage = UsageStore(directory: files.url.appending(path: "statistics"))
        let recording = try recordings.makeRecording(.m4a)
        try FileManager.default.copyItem(at: self.recording, to: recording.url)
        let processor = DictationProcessor(
            transcriber: transcriber, settings: settings, history: history, recordings: recordings, usage: usage,
            vendor: { .openAI }
        )
        let transcript = try await processor.process(recording)
        #expect(transcript.vendor == .parakeet)
        #expect(history.transcripts.map(\.vendor) == [.parakeet])
        #expect(usage.entries.map(\.vendor) == [.parakeet])
        // Older history files have no vendor, and still open.
        let old = Data(#"[{"id":"\#(UUID())","text":"Hi","createdAt":0}]"#.utf8)
        #expect(try JSONDecoder().decode([Transcript].self, from: old).first?.vendor == nil)
    }
}
