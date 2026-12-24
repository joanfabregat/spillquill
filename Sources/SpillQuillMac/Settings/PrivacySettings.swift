import SwiftUI
import SpillQuillCore

struct PrivacySettings: View {
    @Bindable var form: HistoryForm
    let vendor: Vendor?
    let usesICloud: Bool
    let syncsKeys: Bool

    var body: some View {
        Form {
            Section("What leaves your Mac") {
                if vendor == .parakeet {
                    Text("Not your dictations: Parakeet transcribes them on this Mac. Only its model and writing styles "
                        + "are downloaded from the internet.")
                } else {
                    Text("When you stop a dictation, its audio, your languages and your personal dictionary are sent to "
                        + "\(vendor?.name ?? "the service you choose") with your own key"
                        + (usesICloud ? "." : ". They are sent nowhere else."))
                }
                if usesICloud {
                    Text("Your personal dictionary, replacements and languages are also kept in your own iCloud account, to "
                        + "sync them. You can turn that off under General.")
                    if syncsKeys {
                        Text("Your API keys are kept in iCloud Keychain, which encrypts them end to end, so Apple can’t read them.")
                    }
                }
            }
            Section {
                LabeledContent {
                    Link("Read", destination: AppIdentity.privacyPolicy)
                } label: {
                    IconLabel("Privacy policy", symbol: "doc.text.fill", color: .gray)
                }
            }
            Section("History") {
                Picker(selection: Binding(get: { form.limit }, set: { form.setLimit($0) })) {
                    ForEach(HistoryStore.limits, id: \.self) { Text("\($0)").tag($0) }
                } label: {
                    IconLabel(
                        "Transcripts to keep", symbol: "text.bubble.fill", color: .blue,
                        note: "They are kept on this Mac only. Audio is deleted once it is transcribed. If that "
                            + "fails, it is kept for an hour so that you can retry."
                    )
                }
                IconLabel(
                    "Statistics", symbol: "chart.bar.fill", color: .teal,
                    note: "Kept on this Mac too. They are only numbers: words and time for each day and service."
                )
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

/// What SpillQuill may do on this Mac, as macOS shows it under Privacy & Security.
struct PermissionSettings: View {
    let system: SystemStatus
    let fix: @MainActor (Problem.Remedy) -> Void

    var body: some View {
        Form { permissions }.formStyle(.grouped)
    }

    private var permissions: some View {
        Section {
            permission(
                "Microphone", symbol: "mic.fill", color: .red, note: "To record while you dictate.",
                isAllowed: system.microphone == .allowed
            ) { system.allowMicrophone(fix: fix) }
            if Edition.usesAccessibility {
                permission(
                    "Accessibility", symbol: "accessibility", color: .blue,
                    note: "To type the text for you, and to show that you are recording next to your cursor. "
                        + "Without it, the text is put on the clipboard. "
                        + "Text with line breaks is pasted, so macOS may ask about the clipboard, to put its "
                        + "contents back.",
                    isAllowed: system.canPaste
                ) { fix(.accessibilityPermission) }
            }
        }
    }

    private func permission(
        _ name: String, symbol: String, color: Color, note: String, isAllowed: Bool,
        allow: @escaping @MainActor () -> Void
    ) -> some View {
        LabeledContent {
            PermissionButton(name: name, isAllowed: isAllowed, allow: allow)
        } label: {
            IconLabel(name, symbol: symbol, color: color, note: note)
        }
    }
}
