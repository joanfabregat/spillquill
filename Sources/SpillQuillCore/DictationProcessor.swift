import Foundation

/// Turns a recording into a saved transcript. Shared by every platform.
@MainActor
public final class DictationProcessor {
    private let transcriber: any Transcribing
    private let settings: AppSettings
    private let history: HistoryStore
    private let recordings: RecordingStore
    private let usage: UsageStore
    private let vendor: @MainActor () -> Vendor?

    public init(
        transcriber: any Transcribing, settings: AppSettings, history: HistoryStore, recordings: RecordingStore,
        usage: UsageStore, vendor: @escaping @MainActor () -> Vendor?
    ) {
        self.transcriber = transcriber
        self.settings = settings
        self.history = history
        self.recordings = recordings
        self.usage = usage
        self.vendor = vendor
    }

    /// Transcribes, applies replacements, saves to history, then deletes the audio, in that order.
    /// On any failure or cancellation the audio is kept for a retry and the error is rethrown.
    /// The caller pastes only after this returns, so a transcript is always saved first.
    public func process(_ recording: Recording) async throws -> Transcript {
        // The user may choose another one in the meantime.
        let chosen = vendor()
        do {
            let result = try await transcriber.transcription(
                fileAt: recording.url, options: settings.transcriptionOptions
            )
            // Parakeet, when it stood in for the chosen vendor.
            let vendor = result.vendor ?? chosen
            // The transcriber may have finished just as the user cancelled.
            try Task.checkCancellation()
            let text = Replacements.apply(settings.replacements, to: result.text)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw TranscriptionError.noSpeech }
            let transcript = Transcript(text: text, vendor: vendor)
            try history.add(transcript)
            if let vendor {
                // Statistics are not worth failing a dictation for.
                try? usage.add(
                    words: UsageStore.words(in: text), seconds: RecordingFile.length(of: recording.url),
                    vendor: vendor
                )
            }
            recordings.discard(recording)
            return transcript
        } catch {
            recordings.keepForRetry(recording)
            throw error
        }
    }
}
