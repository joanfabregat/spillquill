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
    /// What the last change added, to point it out in the list.
    private(set) var recent: Set<String> = []
    let removals = Removals<String>()
    private let settings: AppSettings
    /// The text that was in the field when the message appeared.
    @ObservationIgnored private var termAtMessage = ""

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// The newest first.
    var terms: [String] { settings.vocabulary.reversed() }

    /// Adds one term, or each one of a list. What cannot be added stays in the field, to be corrected.
    func add() {
        let entries = term.split { $0.isNewline || $0 == "," || $0 == ";" }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !entries.isEmpty else { return show(SettingsError.emptyTerm.localizedDescription, keeping: "") }
        var added: [String] = [], known: [String] = [], refused: [String] = []
        var problem: String?
        // The last one first, so that the list shows them in the order they were typed.
        for entry in entries.reversed() {
            if let existing = settings.vocabulary.first(where: { $0.caseInsensitiveCompare(entry) == .orderedSame }) {
                if !added.contains(existing) { known.append(existing) }
                continue
            }
            do {
                try settings.addTerm(entry)
                added.append(entry)
            } catch {
                refused.insert(entry, at: 0)
                problem = error.localizedDescription
            }
        }
        recent = Set(added.isEmpty ? known : added)
        if problem == nil, added.isEmpty {
            problem = known.count == 1 ? "“\(known[0])” is already in your terms." : "These are already in your terms."
        }
        show(problem, keeping: refused.joined(separator: ", "))
    }

    func termChanged() {
        // Only pasting can put a line break in the field, so this is a list.
        if term.contains(where: \.isNewline) { return add() }
        if term != termAtMessage { errorMessage = nil }
    }

    func remove(_ term: String) {
        guard let index = settings.vocabulary.firstIndex(of: term) else { return }
        removals.add(term, at: index)
        settings.removeTerm(term)
        recent = []
    }

    func restore(_ removal: Removal<String>) {
        guard removals.take(removal) else { return }
        settings.restoreTerm(removal.item, at: removal.index)
        recent = [removal.item]
    }

    private func show(_ message: String?, keeping remaining: String) {
        errorMessage = message
        term = remaining
        termAtMessage = remaining
    }
}

@MainActor
@Observable
final class ReplacementsForm {
    var draft = Replacement(heard: "", wanted: "")
    private(set) var errorMessage: String?
    let removals = Removals<Replacement>()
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
        guard let index = replacements.firstIndex(where: { $0.id == replacement.id }) else { return }
        removals.add(replacements[index], at: index)
        settings.removeReplacement(id: replacement.id)
        if draft.id == replacement.id { reset() }
    }

    func restore(_ removal: Removal<Replacement>) {
        guard removals.take(removal) else { return }
        settings.restoreReplacement(removal.item, at: removal.index)
    }
}

@MainActor
@Observable
final class HistoryForm {
    var asksToClear = false
    private(set) var errorMessage: String?
    private let history: HistoryStore
    private let defaults: UserDefaults
    private static let limitKey = "historyLimit"

    init(history: HistoryStore, defaults: UserDefaults = .standard) {
        self.history = history
        self.defaults = defaults
    }

    /// One of the offered choices, or the default.
    static func savedLimit(in defaults: UserDefaults) -> Int {
        let saved = defaults.integer(forKey: limitKey)
        return HistoryStore.limits.contains(saved) ? saved : HistoryStore.defaultLimit
    }

    var limit: Int { history.limit }

    func setLimit(_ limit: Int) {
        defaults.set(limit, forKey: Self.limitKey)
        do {
            try history.setLimit(limit)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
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
