import Foundation

enum Replacements {
    /// Applies each replacement once, in order, to whole words and phrases, ignoring case.
    static func apply(_ replacements: [Replacement], to text: String) -> String {
        // The same accented letter can be stored in two ways. Use one, so that they match.
        replacements.reduce(text.precomposedStringWithCanonicalMapping, apply)
    }

    private static func apply(_ text: String, _ replacement: Replacement) -> String {
        let words = replacement.heard.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return text }
        var phrase = words.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+")

        // Letters of scripts written without spaces do not mark the inside of a word.
        // Punctuation on its own, such as "…", is never a word, so it may touch one.
        if words.contains(where: { $0.contains { $0.isLetter || $0.isNumber } }) {
            let wordCharacter = "[[\\p{L}\\p{M}\\p{N}_]--[\\p{Han}\\p{Hiragana}\\p{Katakana}]]"
            phrase = "(?<!\(wordCharacter))\(phrase)(?!\(wordCharacter))"
        }
        if replacement.wanted.isEmpty {
            // Remove one neighbouring space too: the one after at the start of a line, sentence part or quote,
            // otherwise the one before.
            phrase = "(?<![^\\s(\\[{\"“‘«¿¡])\(phrase)\\h+|\\h*\(phrase)"
        }

        guard let regex = try? NSRegularExpression(pattern: phrase, options: .caseInsensitive) else { return text }
        return regex.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text),
            withTemplate: NSRegularExpression.escapedTemplate(for: replacement.wanted)
        )
    }
}
