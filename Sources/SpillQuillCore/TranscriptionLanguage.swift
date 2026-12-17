import Foundation

/// The languages offered in settings. OpenAI publishes no list for its current model, so these are the
/// two-letter languages of its earlier speech model, Whisper.
public enum TranscriptionLanguage {
    public static let codes: [String] = """
        af am ar as az ba be bg bn bo br bs ca cs cy da de el en es et eu fa fi fo fr gl gu ha he hi hr ht hu hy id \
        is it ja ka kk km kn ko la lb ln lo lt lv mg mi mk ml mn mr ms mt my ne nl nn no oc pa pl ps pt ro ru sa sd \
        si sk sl sn so sq sr su sv sw ta te tg th tk tl tr tt uk ur uz vi yi yo zh
        """.split(separator: " ").map(String.init)

    public static func name(of code: String, in locale: Locale = .current) -> String {
        let name = locale.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// What its speakers call it, such as "Français".
    public static func nativeName(of code: String) -> String {
        name(of: code, in: Locale(identifier: code))
    }

    /// Matches the code or either name, ignoring case and accents. Best matches first.
    public static func search(_ query: String, in locale: Locale = .current) -> [String] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = codes.sorted {
            name(of: $0, in: locale).localizedStandardCompare(name(of: $1, in: locale)) == .orderedAscending
        }
        guard !query.isEmpty else { return sorted }
        func rank(_ code: String) -> Int? {
            if code == query.lowercased() { return 0 }
            let names = [name(of: code, in: locale), nativeName(of: code)]
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            if names.contains(where: { $0.range(of: query, options: options.union(.anchored)) != nil }) { return 1 }
            return names.contains { $0.range(of: query, options: options) != nil } ? 2 : nil
        }
        return sorted.compactMap { code in rank(code).map { (code, $0) } }
            .enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
    }
}
