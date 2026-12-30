import SwiftUI
import SpillQuillCore

/// Turns corrections on and off, and says what they do and in which languages.
struct CorrectionSettings: View {
    /// Nil on Macs that cannot run the model.
    let model: CorrectionModel?

    var body: some View {
        Form {
            Section {
                if let model {
                    CorrectionSwitch(model: model)
                } else {
                    IconLabel(
                        "Correct my text", symbol: "checkmark", color: .pink,
                        note: "This needs macOS 27.2 or later."
                    )
                }
                languages
            }
            Section("What it corrects") {
                example("Small language mistakes", "He explained me the problem.", "He explained the problem to me.")
                example("Corrections made while speaking", "Let's meet on Tuesday, no, Wednesday.", "Let's meet on Wednesday.")
                example("Spoken emojis", "Great job, thumbs up emoji.", "Great job 👍")
            }
            Section {
                if let model { CorrectionModelRow(model: model) }
                NoteText("Works with every engine and writing style, on this Mac only: your text is not sent anywhere for "
                    + "this. The original is always kept.")
            }
        }
        .formStyle(.grouped)
    }

    private var languages: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Only for \(Self.languageNames)")
                NoteText("Do not turn this on for other languages: it can damage the text. SpillQuill leaves a dictation as "
                    + "it is when it sees another language, but it can miss one, above all in short texts or when you mix "
                    + "languages.")
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    /// Such as "English and French".
    static var languageNames: String {
        let locale = Locale(identifier: "en")
        return TextCorrector.languages.map { TranscriptionLanguage.name(of: $0, in: locale) }
            .formatted(.list(type: .and).locale(locale))
    }

    private func example(_ title: String, _ before: String, _ after: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            Text(before).strikethrough().foregroundStyle(.secondary).accessibilityLabel("Before: \(before)")
            Text(after).accessibilityLabel("After: \(after)")
        }
        .font(.body)
        .padding(.vertical, 2)
    }
}

/// The switch, or the download before there is something to switch on.
private struct CorrectionSwitch: View {
    let model: CorrectionModel

    var body: some View {
        switch model.status {
        case .off, .failed:
            LabeledContent {
                Button("Turn On") { model.turnOn() }
            } label: {
                label("A language model on this Mac improves each dictation. Download, "
                    + "\(CorrectionModel.size.formatted(.byteCount(style: .file))).")
            }
            if case .failed(let message) = model.status { ErrorText(message: message) }
        case .downloading(let fraction):
            let part = min(max(fraction, 0), 1)
            LabeledContent {
                Button("Cancel") { model.cancel() }
            } label: {
                label("Downloading, \(part.formatted(.percent.precision(.fractionLength(0)))). You can keep dictating.")
            }
            ProgressView(value: part).accessibilityLabel("Downloading")
        case .preparing:
            label("A language model on this Mac improves each dictation.")
            ProgressView("Preparing for this Mac…").controlSize(.small)
        case .ready:
            Toggle(isOn: Binding(get: { model.isOn }, set: { $0 ? model.turnOn() : model.turnOff() })) {
                label("A language model on this Mac improves each dictation. It uses memory only while it is on.")
            }
        }
    }

    private func label(_ note: String) -> some View {
        IconLabel("Correct my text", symbol: "checkmark", color: .pink, note: note)
    }
}

/// Which model it is, and how to delete it.
private struct CorrectionModelRow: View {
    @Bindable var model: CorrectionModel

    var body: some View {
        LabeledContent {
            if model.status == .ready {
                Button("Remove…", role: .destructive) { model.asksToRemove = true }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Link("SpillCheck 0.8B", destination: AppIdentity.spillCheck)
                NoteText("Our own language model, trained for SpillQuill by Joan Fabrégat.")
            }
        }
        .confirmationDialog("Remove SpillCheck?", isPresented: $model.asksToRemove) {
            Button("Remove", role: .destructive) { Task { await model.remove() } }
        } message: {
            Text("The download is deleted from this Mac, and your dictations are no longer corrected.")
        }
    }
}
