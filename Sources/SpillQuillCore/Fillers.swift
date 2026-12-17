import Foundation
import NaturalLanguage

/// Takes sounds such as "uh" out of a transcript, for models that write down every one of them.
public enum Fillers {
    /// Only sounds that are not words in any language that the local model knows.
    private static let sounds = "u+h+|uh+m+|erm+|e+uh+|heu+|ehm+|ä+h+|ä+hm+|ö+h+|ö+hm+|øh+|øhm+|h+m+|mmm+"

    /// - Parameter languages: what the user speaks, as ISO 639-1 codes. Empty when they did not say.
    public static func remove(from text: String, languages: [String] = []) -> String {
        let pattern = "(?<![\\p{L}\\p{M}\\p{N}'’-])(?:\(sounds)\(umIsAFiller(in: text, languages) ? "|u+mm*" : ""))"
            + "(?![\\p{L}\\p{M}\\p{N}'’-])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }

        var result = ""
        var position = text.startIndex
        var needsCapital = false
        func append(_ part: Substring) {
            guard let first = part.first else { return }
            result += needsCapital ? first.uppercased() + part.dropFirst() : String(part)
            needsCapital = false
        }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), range.lowerBound >= position else { continue }
            let sound = text[range]
            // In capitals it is more likely an abbreviation.
            if sound.count > 1, sound == sound.uppercased() { continue }
            append(text[position..<range.lowerBound])
            position = range.upperBound

            let kept = result.trimmingSuffix(while: \.isWhitespace)
            let startsSentence = kept.last.map { ".!?".contains($0) } ?? true
            let hadSpace = kept.count < result.count
            var rest = text[position...]
            if startsSentence {
                // "Uh, we left" and "Uh. We left"
                rest = rest.drop { $0.isWhitespace || ",.!?…".contains($0) }
                needsCapital = needsCapital || sound.first?.isUppercase == true
            } else {
                // The commas around the sound were there because of it.
                if kept.last == "," { result = String(kept.dropLast()) } else if hadSpace { result = String(kept) }
                rest = rest.drop { $0 == "," }
                let next = rest.drop(while: \.isWhitespace)
                let isFollowedByAWord = next.first.map { !",.!?…;:)".contains($0) } ?? false
                if isFollowedByAWord, hadSpace { result += " " }
                rest = next
            }
            position = rest.startIndex
        }
        append(text[position...])
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "Um" is a common word in German and Portuguese.
    private static func umIsAFiller(in text: String, _ languages: [String]) -> Bool {
        let exceptions: Set = ["de", "pt"]
        if !languages.isEmpty, exceptions.isDisjoint(with: languages) { return true }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage?.rawValue else { return false }
        return language == "en" || language == "fr"
    }
}

private extension String {
    func trimmingSuffix(while condition: (Character) -> Bool) -> Substring {
        var end = endIndex
        while end > startIndex, condition(self[index(before: end)]) { end = index(before: end) }
        return self[..<end]
    }
}
