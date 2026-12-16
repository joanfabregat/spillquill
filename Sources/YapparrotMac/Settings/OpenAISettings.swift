import SwiftUI
import YapparrotCore

struct OpenAISettings: View {
    @Bindable var apiKey: APIKeyModel
    @Bindable var languages: LanguagesForm
    /// Set on first launch only.
    let welcomeShortcut: String?

    var body: some View {
        Form {
            if let welcomeShortcut {
                Section("Welcome to Yapparrot") {
                    Text("Add your OpenAI API key to begin. Then press \(welcomeShortcut), speak, and press it again: "
                        + "the text appears at your cursor.")
                    NoteText("macOS will ask for the microphone, to record you, and for Accessibility, to paste.")
                }
            }
            Section("API key") {
                LabeledContent("Status", value: apiKey.hasSavedKey ? "A key is saved in your Keychain" : "No key saved")
                SecureField(apiKey.hasSavedKey ? "New key" : "Key", text: $apiKey.draft, prompt: Text("sk-…"))
                    .onSubmit(save)
                HStack {
                    Link("Get a key from OpenAI", destination: URL(string: "https://platform.openai.com/api-keys")!)
                    Spacer()
                    if apiKey.hasSavedKey {
                        Button("Remove…", role: .destructive) { apiKey.asksToRemove = true }
                    }
                    Button("Test & Save", action: save).disabled(!apiKey.canSave)
                }
                keyStatus
                NoteText("You pay OpenAI directly for what you use.")
            }
            Section("Languages") {
                HStack {
                    TextField("Languages you speak", text: $languages.text, prompt: Text("en, fr"))
                        .onSubmit(languages.save)
                    Button("Save", action: languages.save)
                        .disabled(!languages.hasChanges)
                        .accessibilityLabel("Save languages")
                }
                NoteText("Two-letter codes separated by commas. Empty means automatic.")
                ErrorText(message: languages.errorMessage)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove the API key?", isPresented: $apiKey.asksToRemove) {
            Button("Remove", role: .destructive) { apiKey.remove() }
        } message: {
            Text("You cannot dictate until you add a key again.")
        }
    }

    @ViewBuilder private var keyStatus: some View {
        switch apiKey.status {
        case .idle: EmptyView()
        case .testing: ProgressView("Testing the key…").controlSize(.small)
        case .saved: Label("The key works and was saved.", systemImage: "checkmark.circle").foregroundStyle(.green)
        case .removed: NoteText("The key was removed.")
        case .failed(let message): ErrorText(message: message)
        }
    }

    private func save() {
        Task { await apiKey.testAndSave() }
    }
}
