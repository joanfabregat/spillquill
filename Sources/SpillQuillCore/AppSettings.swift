import Foundation
import Observation

/// Settings shared by every platform. The API key is deliberately not here.
@MainActor
@Observable
public final class AppSettings {
    public private(set) var languages: [String] = [] { didSet { changed(oldValue, languages) } }
    public private(set) var vocabulary: [String] = [] { didSet { changed(oldValue, vocabulary) } }
    public private(set) var replacements: [Replacement] = [] { didSet { changed(oldValue, replacements) } }
    /// The address or region of the user's Azure resource. Not a secret.
    public private(set) var microsoftEndpoint = ""

    /// Whether the local model's "uh" and "um" are removed.
    public private(set) var leavesOutFillers = true {
        didSet { changed(oldValue, leavesOutFillers) }
    }

    /// Whether a transcript is fitted to the text before the cursor, with `ContextFit`. Only for this device.
    public private(set) var fitsContext = true

    /// Whether `TextCorrector` corrects each transcript. Only for this device, which needs the language model for it.
    public private(set) var correctsText = false

    /// Called after a change to anything that is synced.
    @ObservationIgnored var onChange: (() -> Void)?

    private let defaults: UserDefaults

    private enum Key {
        static let languages = "transcriptionLanguages"
        static let vocabulary = "vocabulary"
        static let replacements = "replacements"
        static let microsoftEndpoint = "microsoftEndpoint"
        static let leavesOutFillers = "leavesOutFillers"
        static let fitsContext = "fitsContext"
        static let correctsText = "correctsText"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        languages = Self.strings(in: defaults, key: Key.languages)
            .compactMap { try? Validation.language($0) }.withoutDuplicates()
        vocabulary = Self.strings(in: defaults, key: Key.vocabulary)
            .compactMap { try? Validation.term($0) }.withoutDuplicates()
        microsoftEndpoint = defaults.string(forKey: Key.microsoftEndpoint) ?? ""
        leavesOutFillers = defaults.object(forKey: Key.leavesOutFillers) as? Bool ?? true
        fitsContext = defaults.object(forKey: Key.fitsContext) as? Bool ?? true
        correctsText = defaults.object(forKey: Key.correctsText) as? Bool ?? false
        if let data = defaults.object(forKey: Key.replacements) as? Data {
            replacements = (try? JSONDecoder().decode([Replacement].self, from: data)) ?? []
        }
    }

    /// Throws `SettingsError.invalidLanguage` and changes nothing if a code is not valid.
    public func setLanguages(_ codes: [String]) throws {
        languages = try codes.map(Validation.language).withoutDuplicates()
        defaults.set(languages, forKey: Key.languages)
    }

    /// Trims the term and ignores duplicates. Throws `SettingsError` if OpenAI would reject it.
    public func addTerm(_ term: String) throws {
        let term = try Validation.term(term)
        guard !vocabulary.contains(term) else { return }
        vocabulary.append(term)
        defaults.set(vocabulary, forKey: Key.vocabulary)
    }

    public func setMicrosoftEndpoint(_ endpoint: String) {
        microsoftEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(microsoftEndpoint, forKey: Key.microsoftEndpoint)
    }

    public func setFitsContext(_ value: Bool) {
        fitsContext = value
        defaults.set(value, forKey: Key.fitsContext)
    }

    public func setCorrectsText(_ value: Bool) {
        correctsText = value
        defaults.set(value, forKey: Key.correctsText)
    }

    public func setLeavesOutFillers(_ value: Bool) {
        leavesOutFillers = value
        defaults.set(value, forKey: Key.leavesOutFillers)
    }

    public func removeTerm(_ term: String) {
        vocabulary.removeAll { $0 == term }
        defaults.set(vocabulary, forKey: Key.vocabulary)
    }

    /// Puts a removed term back where it was. Does nothing if it has been added again since, in capitals or not.
    public func restoreTerm(_ term: String, at index: Int) {
        guard !vocabulary.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) else { return }
        vocabulary.insert(term, at: min(index, vocabulary.count))
        defaults.set(vocabulary, forKey: Key.vocabulary)
    }

    /// Throws `SettingsError.emptyReplacement` if `heard` is blank. `wanted` may be empty.
    /// Updates the entry with the same id, or adds it.
    public func saveReplacement(_ replacement: Replacement) throws {
        var replacement = replacement
        replacement.heard = replacement.heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !replacement.heard.isEmpty else { throw SettingsError.emptyReplacement }
        var updated = replacements
        if let index = updated.firstIndex(where: { $0.id == replacement.id }) {
            updated[index] = replacement
        } else {
            updated.append(replacement)
        }
        try store(updated)
    }

    public func removeReplacement(id: Replacement.ID) {
        // Encoding plain strings and UUIDs cannot fail.
        try? store(replacements.filter { $0.id != id })
    }

    /// Puts a removed replacement back where it was.
    public func restoreReplacement(_ replacement: Replacement, at index: Int) {
        guard !replacements.contains(where: { $0.id == replacement.id }) else { return }
        var updated = replacements
        updated.insert(replacement, at: min(index, updated.count))
        try? store(updated)
    }

    /// Takes over what comes from another device. Leaves out what this version does not accept.
    public func apply(languages: [String], vocabulary: [String], replacements: [Replacement], leavesOutFillers: Bool) {
        let languages = languages.filter { (try? Validation.language($0)) == $0 }.withoutDuplicates()
        let vocabulary = vocabulary.filter { (try? Validation.term($0)) == $0 }.withoutDuplicates()
        if languages != self.languages { try? setLanguages(languages) }
        if vocabulary != self.vocabulary {
            self.vocabulary = vocabulary
            defaults.set(vocabulary, forKey: Key.vocabulary)
        }
        if replacements != self.replacements { try? store(replacements) }
        if leavesOutFillers != self.leavesOutFillers { setLeavesOutFillers(leavesOutFillers) }
    }

    /// Always spelled right, without being in the user's list.
    private static let builtInTerm = "SpillQuill"

    public var transcriptionOptions: TranscriptionOptions {
        // Last, because some vendors only take the first ones of a long list.
        let hasBuiltIn = vocabulary.contains { $0.caseInsensitiveCompare(Self.builtInTerm) == .orderedSame }
        return TranscriptionOptions(
            languages: languages, keywords: vocabulary + (hasBuiltIn ? [] : [Self.builtInTerm]),
            leavesOutFillers: leavesOutFillers
        )
    }

    private func changed<Value: Equatable>(_ old: Value, _ new: Value) {
        if old != new { onChange?() }
    }

    private func store(_ updated: [Replacement]) throws {
        defaults.set(try JSONEncoder().encode(updated), forKey: Key.replacements)
        replacements = updated
    }

    private static func strings(in defaults: UserDefaults, key: String) -> [String] {
        (defaults.array(forKey: key) ?? []).compactMap { $0 as? String }
    }
}

public enum SettingsError: Error, Equatable, Sendable {
    case emptyTerm
    case termHasForbiddenCharacters
    case invalidLanguage(String)
    case emptyReplacement
}

extension SettingsError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .emptyTerm: "The term is empty. Type a name or word to add."
        case .termHasForbiddenCharacters:
            "A term must fit on one line and cannot contain < or >. Remove them and try again."
        case .invalidLanguage(let code):
            "“\(code)” is not a known language code. Use two letters, such as en or fr."
        case .emptyReplacement: "The text to replace is empty. Type what SpillQuill tends to hear."
        }
    }
}
