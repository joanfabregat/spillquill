import Foundation

/// Fits a transcript to the text before the cursor: a space so that it does not stick to the previous word, a capital
/// letter at the start of a sentence, and a small letter for a common word that continues one.
public enum ContextFit {
    /// How many characters before the cursor are read. Enough to see the end of the previous sentence, and no more.
    public static let window = 3

    /// `before` is up to `window` characters before the cursor: empty at the start of the field, nil if unknown, in
    /// which case the text stays as it is.
    public static func fit(_ text: String, after before: String?) -> String {
        guard let before, let first = text.first else { return text }
        var result = text
        switch position(after: before) {
        case .startOfSentence: result = capitalized(result)
        case .middleOfSentence: result = continuing(result)
        case .unknown: break
        }
        if let last = before.last, !last.isWhitespace, !opening.contains(last),
           !first.isWhitespace, !closing.contains(first) {
            result = " " + result
        }
        return result
    }

    private enum Position { case startOfSentence, middleOfSentence, unknown }

    private static let opening: Set<Character> = ["(", "[", "{", "\"", "'", "“", "‘", "«", "¿", "¡", "/", "-", "–", "—"]
    private static let closing: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "}", "…", "”", "’", "»"]
    private static let sentenceEnds: Set<Character> = [".", "!", "?", "…"]
    private static let continuations: Set<Character> = [",", ";", ":"]

    private static func position(after before: String) -> Position {
        if before.last?.isNewline == true { return .startOfSentence }
        guard let visible = before.last(where: { !$0.isWhitespace }) else {
            // Only spaces: the start of the field if that is all there is, otherwise nothing is known.
            return before.count < window ? .startOfSentence : .unknown
        }
        if sentenceEnds.contains(visible) { return .startOfSentence }
        if visible.isLetter || visible.isNumber || continuations.contains(visible) { return .middleOfSentence }
        return .unknown
    }

    private static func capitalized(_ text: String) -> String {
        guard let first = text.first, first.isLowercase else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// Only common words lose their capital: names, "I" and words in capitals stay as they are.
    private static func continuing(_ text: String) -> String {
        guard let first = text.first, first.isUppercase else { return text }
        let letters = text.prefix(while: \.isLetter)
        let rest = text.dropFirst(letters.count)
        let isElided = rest.first == "'" || rest.first == "’"
        let word = letters.lowercased()
        guard letters.count == 1 || letters.dropFirst().allSatisfy(\.isLowercase) else { return text }
        guard isElided ? elisions.contains(word) : commonWords.contains(word) else { return text }
        return first.lowercased() + text.dropFirst()
    }

    /// French words that lose their vowel before another word, as in "c'est" or "l'heure".
    private static let elisions: Set<String> = ["c", "d", "j", "l", "m", "n", "qu", "s", "t"]

    /// In the languages most likely to be dictated. Words that are also names or polite forms, such as German "Sie",
    /// are left out, because their capital can be right.
    private static let commonWords: Set<String> = [
        // English
        "a", "an", "and", "as", "at", "but", "for", "if", "in", "is", "it", "its", "my", "of", "on", "or", "our",
        "so", "that", "the", "their", "then", "there", "these", "they", "this", "those", "to", "was", "we", "were",
        "what", "when", "which", "with", "you", "your",
        // French
        "alors", "au", "aux", "avec", "ce", "ces", "cet", "cette", "comme", "dans", "de", "des", "donc", "du", "elle",
        "elles", "en", "et", "il", "ils", "je", "la", "le", "les", "leur", "leurs", "ma", "mais", "mes", "mon",
        "nous", "ou", "par", "pour", "puis", "quand", "que", "qui", "sa", "ses", "si", "son", "sur", "tu", "un",
        "une", "vous",
        // Spanish
        "el", "los", "las", "una", "y", "pero", "entonces", "con", "para", "por", "lo", "es",
        // German
        "der", "die", "das", "ein", "eine", "und", "aber", "oder", "dann", "ich", "er", "wir", "mit",
        // Italian
        "gli", "e", "ma", "poi", "che", "di", "per",
    ]
}
