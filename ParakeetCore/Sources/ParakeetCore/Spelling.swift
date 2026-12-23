import Foundation

/// Writes the words of the Personal Dictionary with the capitals they have there. The model often hears the right word
/// but writes "postgreSQL" or "grenoble".
enum Spelling {
    static func restore(_ keywords: [String], in text: String) -> String {
        // The longest first, so that a word inside another one does not get in the way.
        keywords.sorted { $0.count > $1.count }.reduce(text) { text, keyword in
            let keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            // Without capitals of its own, a word may have one at the start of a sentence.
            guard keyword.contains(where: \.isUppercase) else { return text }
            let parts = keyword.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
            return text.replacingOccurrences(
                of: "(?<![\\p{L}\\p{N}])" + parts.joined(separator: "\\s+") + "(?![\\p{L}\\p{N}])",
                with: NSRegularExpression.escapedTemplate(for: keyword), options: [.regularExpression, .caseInsensitive])
        }
    }
}
