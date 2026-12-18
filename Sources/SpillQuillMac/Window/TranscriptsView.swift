import Observation
import SwiftUI
import SpillQuillCore

@MainActor
@Observable
final class TranscriptsModel {
    private(set) var copiedID: Transcript.ID?

    private let history: HistoryStore
    private let recordings: RecordingStore
    private let copyText: @MainActor (String) -> Void
    let retry: @MainActor (Recording) -> Void
    let discard: @MainActor (Recording) -> Void

    init(
        history: HistoryStore, recordings: RecordingStore, copy: @escaping @MainActor (String) -> Void,
        retry: @escaping @MainActor (Recording) -> Void, discard: @escaping @MainActor (Recording) -> Void
    ) {
        self.history = history
        self.recordings = recordings
        copyText = copy
        self.retry = retry
        self.discard = discard
    }

    var entries: [TranscriptEntry] { TranscriptEntry.list(history.transcripts, failed: recordings.pending) }

    func copy(_ transcript: Transcript) {
        copyText(transcript.text)
        copiedID = transcript.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copiedID == transcript.id { copiedID = nil }
        }
    }
}

struct TranscriptsView: View {
    let model: TranscriptsModel
    @Bindable var history: HistoryForm
    let shortcut: GlobalShortcut

    var body: some View {
        // No toolbar, so that the title looks the same as on the other pages.
        list
            .confirmationDialog("Clear the history?", isPresented: $history.asksToClear) {
                Button("Clear History", role: .destructive, action: history.clear)
            } message: {
                Text("The saved transcripts will be deleted. This cannot be undone.")
            }
    }

    @ViewBuilder private var list: some View {
        if model.entries.isEmpty {
            ContentUnavailableView {
                Label("No transcripts yet", systemImage: "waveform")
            } description: {
                Text("Hold \(shortcut.current.textInSentence) and speak, then let go. "
                    + "Press it twice to keep recording until you press it again.")
            }
        } else {
            Form {
                ForEach(model.entries) { entry in
                    Section {
                        switch entry {
                        case .transcript(let transcript): row(transcript)
                        case .failed(let recording): row(recording)
                        }
                    }
                }
                Section {
                    NoteText("SpillQuill keeps the latest \(history.limit) transcripts, on this Mac only. You can "
                        + "change that under Privacy. Audio that could not be transcribed is deleted after an hour.")
                    Button("Clear History…", systemImage: "trash", role: .destructive) { history.asksToClear = true }
                    ErrorText(message: history.errorMessage)
                }
            }
            .formStyle(.grouped)
        }
    }

    private func row(_ transcript: Transcript) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(transcript.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Text(transcript.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                let isCopied = model.copiedID == transcript.id
                Button(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc") {
                    model.copy(transcript)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func row(_ recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Could not be transcribed", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            HStack {
                Text(recording.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Discard…", role: .destructive) { model.discard(recording) }
                Button("Retry", systemImage: "arrow.clockwise") { model.retry(recording) }
            }
        }
        .padding(.vertical, 4)
    }
}
