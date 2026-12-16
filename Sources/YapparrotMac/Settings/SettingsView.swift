import SwiftUI
import YapparrotCore

struct SettingsView: View {
    @Bindable var navigation: SettingsNavigation
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let languages: LanguagesForm
    let vocabulary: VocabularyForm
    let replacements: ReplacementsForm
    let history: HistoryForm
    let shortcut: GlobalShortcut
    let apiKey: APIKeyModel
    let fix: @MainActor (Problem.Remedy) -> Void

    var body: some View {
        TabView(selection: $navigation.tab) {
            Tab("General", systemImage: "gearshape", value: .general) {
                GeneralSettings(system: system, recorder: recorder, shortcut: shortcut, fix: fix)
            }
            Tab("OpenAI", systemImage: "key", value: .openAI) {
                OpenAISettings(
                    apiKey: apiKey, languages: languages,
                    welcomeShortcut: navigation.showsWelcome ? shortcut.current.displayText : nil
                )
            }
            Tab("Vocabulary", systemImage: "text.book.closed", value: .vocabulary) {
                VocabularySettings(form: vocabulary)
            }
            Tab("Replacements", systemImage: "arrow.left.arrow.right", value: .replacements) {
                ReplacementSettings(form: replacements)
            }
            Tab("Privacy", systemImage: "hand.raised", value: .privacy) {
                PrivacySettings(form: history)
            }
        }
        .padding()
        .frame(width: 560, height: 500)
        .onChange(of: navigation.tab) { recorder.stop() }
    }
}

/// A validation or failure message. Shows nothing when there is none.
struct ErrorText: View {
    let message: String?

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct NoteText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
