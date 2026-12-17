import SwiftUI
import SpillQuillCore

struct PrivacySettings: View {
    @Bindable var form: HistoryForm
    let vendor: Vendor?
    let usesICloud: Bool
    let launches: LaunchCounter

    var body: some View {
        Form {
            Section("What leaves your Mac") {
                if vendor == .parakeet {
                    Text("Not your dictations: Parakeet transcribes them on this Mac. Only its download comes from "
                        + "the internet.")
                } else {
                    Text("When you stop a dictation, its audio, your languages and your vocabulary are sent to "
                        + "\(vendor?.name ?? "the service you choose") with your own key"
                        + (usesICloud ? "." : ". They are sent nowhere else."))
                }
                if usesICloud {
                    Text("Your vocabulary, replacements and languages are also kept in your own iCloud account, to "
                        + "sync them. You can turn that off under General.")
                }
                Toggle("Count when SpillQuill opens", isOn: Binding(
                    get: { launches.isOn }, set: { launches.set($0) }
                ))
                NoteText("Tells the developer’s own server which version was opened, to learn how many people use it. "
                    + "Like any server, it sees your IP address. It gets nothing that you say, write or set.")
            }
            Section("History") {
                Text("The latest \(HistoryStore.limit) transcripts are kept on this Mac. Audio is deleted once it is "
                    + "transcribed. If that fails, it is kept for an hour so that you can retry.")
                Text("Statistics are kept too. They are only numbers: words and time for each day and service.")
                Button("Clear History…", role: .destructive) { form.asksToClear = true }
                    .disabled(form.isEmpty)
                ErrorText(message: form.errorMessage)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Clear the history?", isPresented: $form.asksToClear) {
            Button("Clear History", role: .destructive, action: form.clear)
        } message: {
            Text("The saved transcripts will be deleted. This cannot be undone.")
        }
    }
}
