import Foundation

/// Turns a recording into a saved transcript. Shared by every platform.
@MainActor
public final class DictationProcessor {
    private let transcriber: any Transcribing
    private let settings: AppSettings
    private let history: HistoryStore
    private let recordings: RecordingStore

    public init(
        transcriber: any Transcribing, settings: AppSettings, history: HistoryStore, recordings: RecordingStore
    ) {
        self.transcriber = transcriber
        self.settings = settings
        self.history = history
        self.recordings = recordings
    }

    /// Transcribes, applies replacements, saves to history, then deletes the audio, in that order.
    /// On any failure or cancellation the audio is kept for a retry and the error is rethrown.
    /// The caller pastes only after this returns, so a transcript is always saved first.
    public func process(_ recording: Recording) async throws -> Transcript {
        let text = try await transcriber.transcribe(fileAt: recording.url, options: settings.transcriptionOptions)
        let transcript = Transcript(text: text)
        try history.add(transcript)
        recordings.discard(recording)
        return transcript
    }
}
