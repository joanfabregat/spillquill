import Foundation
import Observation
import SpillQuillCore

// What the user is typing on each page, before it is valid and saved. These are classes instead of `@State`
// because the current SDK implements `@State` with a macro that only ships with Xcode, not with the
// Command Line Tools.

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
