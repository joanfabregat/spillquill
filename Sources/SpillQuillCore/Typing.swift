import Foundation

/// Whether the keyboard on the iPhone and iPad offers letters.
public enum LetterMode: String, CaseIterable, Sendable {
    case off, button, always

    public static let key = "keyboardLetters"

    public static func saved(in defaults: UserDefaults) -> LetterMode {
        defaults.string(forKey: key).flatMap(LetterMode.init(rawValue:)) ?? .button
    }

    public var name: String {
        switch self {
        case .off: "Off"
        case .button: "Open with a button"
        case .always: "Always open"
        }
    }
}

public enum LetterPage: Sendable { case letters, numbers, symbols }

/// Where the letters are. Each page has three rows; the keyboard adds shift, delete, space and return around them.
public enum LetterLayout: String, CaseIterable, Sendable {
    case qwerty, azerty

    public static let key = "keyboardLayout"

    public static func saved(in defaults: UserDefaults, languages: [String] = Locale.preferredLanguages) -> LetterLayout {
        defaults.string(forKey: key).flatMap(LetterLayout.init(rawValue:)) ?? suggested(for: languages)
    }

    /// AZERTY for French, except in Canada and Switzerland, where other layouts are usual.
    public static func suggested(for languages: [String]) -> LetterLayout {
        guard let first = languages.first else { return .qwerty }
        let locale = Locale(identifier: first)
        guard locale.language.languageCode?.identifier == "fr" else { return .qwerty }
        return ["CA", "CH"].contains(locale.region?.identifier) ? .qwerty : .azerty
    }

    public var name: String { rawValue.uppercased() }

    public func rows(_ page: LetterPage, currency: String = "€") -> [[String]] {
        switch page {
        case .letters:
            switch self {
            case .qwerty: Self.keys("qwertyuiop", "asdfghjkl", "zxcvbnm")
            case .azerty: Self.keys("azertyuiop", "qsdfghjklm", "wxcvbn'")
            }
        case .numbers: Self.keys("1234567890", "-/:;()\(currency)&@\"", ".,?!'")
        case .symbols:
            Self.keys("[]{}#%^*+=", "_\\|~<>\(Self.currencies.filter { $0 != currency }.prefix(3).joined())•", ".,?!'")
        }
    }

    public static let currencies = ["€", "$", "£", "¥"]

    private static func keys(_ rows: String...) -> [[String]] { rows.map { $0.map(String.init) } }
}

/// What a long press on a key offers, the most likely first.
public enum KeyAlternatives {
    public static func of(_ key: String) -> [String] {
        if let found = table[key] { return found.map(String.init) }
        if LetterLayout.currencies.contains(key) { return LetterLayout.currencies.filter { $0 != key } }
        return []
    }

    private static let table: [String: String] = [
        "a": "àâæáäãåā", "c": "çćč", "e": "éèêëėęē", "i": "îïíìī", "l": "ł", "n": "ñń", "o": "ôœóöòõøō",
        "s": "ßśš", "u": "ùûüúū", "y": "ÿý", "z": "žźż",
        "'": "’‘`", "\"": "«»“”„", "-": "–—•", ".": "…", "?": "¿", "!": "¡", "&": "§", "0": "°", "%": "‰", "=": "≠≈",
        "/": "\\",
    ]
}

/// The small things a keyboard does for you while you type.
public enum Typing {
    public enum Capitals: Sendable { case none, words, sentences, all }

    /// `before` is the text before the cursor, nil or empty at the start.
    public static func startsWithCapital(after before: String?, _ capitals: Capitals) -> Bool {
        switch capitals {
        case .none: return false
        case .all: return true
        case .words: return before?.last.map(\.isWhitespace) ?? true
        case .sentences:
            guard let before, let last = before.last else { return true }
            if last.isNewline { return true }
            guard last.isWhitespace else { return false }
            let text = before.reversed().drop { $0.isWhitespace && !$0.isNewline }
            guard let end = text.first(where: { !"\"'”’»)]".contains($0) }) else { return true }
            return end.isNewline || ".!?…".contains(end)
        }
    }

    /// A second space in a row ends the sentence, as on Apple's keyboard.
    public static func spaceEndsSentence(after before: String?) -> Bool {
        guard let before, before.last == " ", let end = before.dropLast().last else { return false }
        return end.isLetter || end.isNumber || "\"'”’»)]%€$£¥".contains(end)
    }

    /// How many characters to delete to remove the last word and the spaces after it.
    public static func lastWordLength(in before: String?) -> Int {
        guard let before else { return 1 }
        let spaces = before.reversed().prefix { $0.isWhitespace }.count
        let word = before.dropLast(spaces).reversed().prefix { !$0.isWhitespace }.count
        return max(1, spaces + word)
    }

    /// One capital for one letter: "ß" has a capital of its own, which `uppercased()` writes as "SS".
    public static func capital(_ letter: String) -> String { letter == "ß" ? "ẞ" : letter.uppercased() }
}
