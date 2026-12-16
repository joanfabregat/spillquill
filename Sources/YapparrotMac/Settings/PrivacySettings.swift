import SwiftUI
import YapparrotCore

struct PrivacySettings: View {
    @Bindable var form: HistoryForm

    var body: some View {
        Form {
            Section("What leaves your Mac") {
                Text("When you stop a dictation, its audio, your languages and your vocabulary are sent to OpenAI "
                    + "with your own key, and nothing is sent anywhere else.")
            }
            Section("History") {
                Text("The latest \(HistoryStore.limit) transcripts are kept on this Mac. Audio is deleted once it is "
                    + "transcribed, and kept only if that fails, so that you can retry.")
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
