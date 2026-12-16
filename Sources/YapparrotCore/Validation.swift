import Foundation

/// Rules that OpenAI applies to hints. One invalid hint makes it reject the whole request.
enum Validation {
    private static let languageCodes = Set(
        Locale.LanguageCode.isoLanguageCodes.map(\.identifier).filter { $0.count == 2 }
    )

    static func term(_ raw: String) throws -> String {
        let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { throw SettingsError.emptyTerm }
        let isForbidden = term.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: true
            default: scalar == "<" || scalar == ">"
            }
        }
        guard !isForbidden else { throw SettingsError.termHasForbiddenCharacters }
        return term
    }

    static func language(_ raw: String) throws -> String {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard languageCodes.contains(code) else { throw SettingsError.invalidLanguage(raw) }
        return code
    }
}

extension Array where Element: Hashable {
    /// Keeps the first of each value, in order.
    func withoutDuplicates() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
