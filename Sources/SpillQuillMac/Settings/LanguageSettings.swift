import Observation
import SwiftUI
import SpillQuillCore

@MainActor
@Observable
final class LanguagesForm {
    var query = ""
    private(set) var errorMessage: String?

    private let settings: AppSettings
    private let macLanguages: [String]

    init(settings: AppSettings, macLanguages: [String] = Locale.preferredLanguages) {
        self.settings = settings
        self.macLanguages = macLanguages
    }

    var selected: [String] { settings.languages }
    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// While searching, every match. Otherwise the languages this Mac is set up for.
    var choices: [String] {
        let codes = isSearching ? TranscriptionLanguage.search(query) : suggestions
        return codes.filter { !selected.contains($0) }
    }

    private var suggestions: [String] {
        var seen = Set<String>()
        return macLanguages
            .compactMap { Locale(identifier: $0).language.languageCode?.identifier }
            .filter { TranscriptionLanguage.codes.contains($0) && seen.insert($0).inserted }
    }

    func add(_ code: String) {
        change(to: selected + [code])
        query = ""
    }

    func addFirstMatch() {
        if isSearching, let code = choices.first { add(code) }
    }

    func remove(_ code: String) { change(to: selected.filter { $0 != code }) }

    private func change(to codes: [String]) {
        do {
            try settings.setLanguages(codes)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct LanguageSettings: View {
    @Bindable var form: LanguagesForm

    var body: some View {
        Form {
            Section("Languages you speak") {
                if form.selected.isEmpty {
                    Label("Automatic", systemImage: "sparkles")
                    NoteText("The language is recognized by itself. Add yours below if it sometimes guesses wrong.")
                }
                ForEach(form.selected, id: \.self) { code in
                    row(code) {
                        Button("Remove", systemImage: "minus.circle") { form.remove(code) }
                            .labelStyle(.iconOnly)
                            .accessibilityLabel("Remove \(TranscriptionLanguage.name(of: code))")
                    }
                }
                if form.selected.count > 1 { NoteText("You can switch between these from one dictation to the next.") }
                ErrorText(message: form.errorMessage)
            }
            Section("Add a language") {
                TextField("Search", text: $form.query, prompt: Text("French, Español, 日本語…"))
                    .onSubmit(form.addFirstMatch)
                if form.isSearching && form.choices.isEmpty { NoteText("No other language matches.") }
                ForEach(form.choices, id: \.self) { code in
                    row(code) {
                        Button("Add", systemImage: "plus.circle.fill") { form.add(code) }
                            .labelStyle(.iconOnly)
                            .accessibilityLabel("Add \(TranscriptionLanguage.name(of: code))")
                    }
                }
                if !form.isSearching && !form.choices.isEmpty {
                    NoteText("Suggested from your Mac’s languages. Search to find any other.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ code: String, @ViewBuilder button: () -> some View) -> some View {
        let name = TranscriptionLanguage.name(of: code)
        let nativeName = TranscriptionLanguage.nativeName(of: code)
        return LabeledContent {
            button().buttonStyle(.borderless)
        } label: {
            Text(name)
            if nativeName != name { NoteText(nativeName) }
        }
    }
}
