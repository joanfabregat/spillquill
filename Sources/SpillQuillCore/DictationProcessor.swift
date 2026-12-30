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
    private let corrector: TextCorrector?
    private var correction: Task<String?, Never>?

    /// - Parameter corrector: used while `AppSettings.correctsText` is on. Nil where there is no language model.
    public init(
        transcriber: any Transcribing, settings: AppSettings, history: HistoryStore, recordings: RecordingStore,
        usage: UsageStore, vendor: @escaping @MainActor () -> Vendor?, corrector: TextCorrector? = nil
    ) {
        self.transcriber = transcriber
        self.settings = settings
        self.history = history
        self.recordings = recordings
        self.usage = usage
        self.vendor = vendor
        self.corrector = corrector
    }

    /// Transcribes, applies replacements, saves to history, then deletes the audio, in that order.
    /// On any failure or cancellation the audio is kept for a retry and the error is rethrown.
    /// The caller pastes only after this returns, so a transcript is always saved first.
    ///
    /// The text is corrected after all that. Whatever goes wrong there, the text as it was transcribed is the result.
    /// - Parameter onCorrecting: called once the text is saved, if it is going to be corrected.
    public func process(
        _ recording: Recording, onCorrecting: @MainActor () -> Void = {}
    ) async throws -> Transcript {
        let (transcript, spoken) = try await transcribed(recording)
        guard settings.correctsText, let corrector, TextCorrector.accepts(transcript.text, spoken: spoken) else {
            return transcript
        }
        onCorrecting()
        return await corrected(transcript, by: corrector)
    }

    /// Makes `process` return at once with the text as it was transcribed.
    public func skipCorrection() { correction?.cancel() }

    /// The saved transcript, and the languages in it if the service says so.
    private func transcribed(_ recording: Recording) async throws -> (Transcript, spoken: [String]) {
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
            return (transcript, result.languages)
        } catch {
            recordings.keepForRetry(recording)
            throw error
        }
    }

    private func corrected(_ transcript: Transcript, by corrector: TextCorrector) async -> Transcript {
        let correction = Task { await corrector.correction(of: transcript.text) }
        self.correction = correction
        let text = await withTaskCancellationHandler { await correction.value } onCancel: { correction.cancel() }
        self.correction = nil
        guard let text else { return transcript }
        let corrected = Transcript(
            id: transcript.id, text: text, createdAt: transcript.createdAt, vendor: transcript.vendor,
            original: transcript.text
        )
        // The user may have cleared the history in the meantime. If saving fails, the text as it was said is on disk.
        if history.transcripts.contains(where: { $0.id == transcript.id }) { try? history.replace(corrected) }
        return corrected
    }
}
