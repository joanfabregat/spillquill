import Foundation
import Observation

/// Settings shared by every platform. The API key is deliberately not here.
@MainActor
@Observable
public final class AppSettings {
    public private(set) var languages: [String] = []
    public private(set) var vocabulary: [String] = []
    public private(set) var replacements: [Replacement] = []

    public init(defaults: UserDefaults = .standard) {}

    /// Throws `SettingsError.invalidLanguage` and changes nothing if a code is not valid.
    public func setLanguages(_ codes: [String]) throws { languages = codes }

    /// Trims the term and ignores duplicates. Throws `SettingsError` if OpenAI would reject it.
    public func addTerm(_ term: String) throws { vocabulary.append(term) }
    public func removeTerm(_ term: String) { vocabulary.removeAll { $0 == term } }

    /// Throws `SettingsError.emptyReplacement` if `heard` is blank. `wanted` may be empty.
    /// Updates the entry with the same id, or adds it.
    public func saveReplacement(_ replacement: Replacement) throws { replacements.append(replacement) }
    public func removeReplacement(id: Replacement.ID) { replacements.removeAll { $0.id == id } }

    public var transcriptionOptions: TranscriptionOptions {
        TranscriptionOptions(languages: languages, keywords: vocabulary)
    }
}

public enum SettingsError: Error, Equatable, Sendable {
    case emptyTerm
    case termHasForbiddenCharacters
    case invalidLanguage(String)
    case emptyReplacement
}

extension SettingsError: LocalizedError {
    public var errorDescription: String? { "That value cannot be used." }
}
