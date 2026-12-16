import Foundation
import Observation
import YapparrotCore

// What the user is typing in each tab, before it is valid and saved. These are classes instead of `@State`
// because the current SDK implements `@State` with a macro that only ships with Xcode, not with the
// Command Line Tools.

@MainActor
@Observable
final class LanguagesForm {
    var text: String
    private(set) var errorMessage: String?
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        text = Self.format(settings.languages)
    }

    var hasChanges: Bool { Self.parse(text) != settings.languages }

    func save() {
        do {
            try settings.setLanguages(Self.parse(text))
            text = Self.format(settings.languages)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func parse(_ text: String) -> [String] {
        text.split { $0 == "," || $0.isWhitespace }.map { $0.lowercased() }
    }

    private static func format(_ codes: [String]) -> String { codes.joined(separator: ", ") }
}

@MainActor
@Observable
final class VocabularyForm {
    var term = ""
    private(set) var errorMessage: String?
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
    }

    var terms: [String] { settings.vocabulary }

    func add() {
        do {
            try settings.addTerm(term)
            term = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(_ term: String) { settings.removeTerm(term) }
}

@MainActor
@Observable
final class ReplacementsForm {
    var draft = Replacement(heard: "", wanted: "")
    private(set) var errorMessage: String?
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
    }

    var replacements: [Replacement] { settings.replacements }
    var isEditing: Bool { replacements.contains { $0.id == draft.id } }

    func edit(_ replacement: Replacement) {
        draft = replacement
        errorMessage = nil
    }

    func reset() { edit(Replacement(heard: "", wanted: "")) }

    func save() {
        do {
            try settings.saveReplacement(draft)
            reset()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(_ replacement: Replacement) {
        settings.removeReplacement(id: replacement.id)
        if draft.id == replacement.id { reset() }
    }
}

@MainActor
@Observable
final class HistoryForm {
    var asksToClear = false
    private(set) var errorMessage: String?
    private let history: HistoryStore

    init(history: HistoryStore) {
        self.history = history
    }

    var isEmpty: Bool { history.transcripts.isEmpty }

    func clear() {
        do {
            try history.clear()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
