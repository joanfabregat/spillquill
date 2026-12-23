import Foundation

/// Makes the words of the Personal Dictionary more likely while the model writes.
///
/// A piece that starts one of the words, or continues one that has been started, gets a head start over the others. The
/// idea and the size of the head start come from FluidAudio, which measured several.
struct DictionaryBias {
    private static let boost: Float = 4.5
    private static let shortest = 3

    private struct Word {
        /// As the model spells it, in lower case, with "▁" before each part: "▁steve▁jobs".
        let spelling: [Unicode.Scalar]
        /// Set when the model can only start this word with one letter, as "Giano" with "▁G".
        let letterStarts: Set<Int>
    }

    private let words: [Word]
    private let tokens: [String: [Int]]
    private let texts: [Int: [Unicode.Scalar]]
    private let letters: Set<Int>
    private let longest: Int
    /// The end of what has been written, as long as the longest word.
    private var written: [Unicode.Scalar] = []
    private var boosted: [Int: Bool]

    /// Nil when there is nothing to look out for.
    init?(_ keywords: [String], vocabulary: Vocabulary) {
        var tokens: [String: [Int]] = [:], exact: [String: Int] = [:]
        var texts: [Int: [Unicode.Scalar]] = [:]
        for (token, piece) in vocabulary.pieces {
            let piece = piece.precomposedStringWithCanonicalMapping
            exact[piece] = token
            tokens[piece.lowercased(), default: []].append(token)
            texts[token] = Array(piece.lowercased().unicodeScalars)
        }
        words = keywords.compactMap { keyword in
            guard keyword.filter({ !$0.isWhitespace }).count >= Self.shortest else { return nil }
            let cased = Self.spelling(keyword)
            let start = (3...max(3, cased.count)).contains { cased.count >= $0 && exact[Self.string(cased[..<$0])] != nil }
            let letter = start ? nil : exact[Self.string(cased.prefix(2))]
            return Word(spelling: Self.spelling(keyword.lowercased()), letterStarts: letter.map { [$0] } ?? [])
        }
        guard !words.isEmpty else { return nil }
        self.tokens = tokens
        self.texts = texts
        letters = Set(texts.filter { $0.value.count == 2 && $0.value[0] == Vocabulary.wordStart && $0.value[1].properties.isAlphabetic }.keys)
        longest = words.map(\.spelling.count).max()!
        boosted = [:]
        boosted = candidates()
    }

    /// The token to write instead of `token`, if a word of the dictionary makes another one win.
    func choice(insteadOf token: Int, blank: Int, among candidates: [(token: Int, score: Float)]) -> Int {
        guard let current = candidates.first(where: { $0.token == token }) else { return token }
        var best = token, highest = current.score + (boosted[token] == false ? Self.boost : 0)
        for candidate in candidates where candidate.token != blank && candidate.token != token {
            guard let isLetter = boosted[candidate.token], candidate.score.isFinite else { continue }
            // A single letter is so common that it may only take the place of another one.
            if isLetter, !letters.contains(token) || texts[token] == texts[candidate.token] { continue }
            if candidate.score + Self.boost > highest { (best, highest) = (candidate.token, candidate.score + Self.boost) }
        }
        return best
    }

    mutating func wrote(_ token: Int) {
        guard let text = texts[token] else { return }
        written = Array((written + text).suffix(longest))
        boosted = candidates()
    }

    /// The tokens with a head start, and whether each is only a single letter that starts a word.
    private func candidates() -> [Int: Bool] {
        var result: [Int: Bool] = [:]
        for word in words {
            for token in word.letterStarts where result[token] == nil { result[token] = true }
            for done in 0..<word.spelling.count where done <= written.count && written.suffix(done).elementsEqual(word.spelling[..<done]) {
                var piece = String.UnicodeScalarView()
                for scalar in word.spelling[done...] {
                    piece.append(scalar)
                    // "▁" alone, or with one letter, starts far too many other words.
                    if piece.count == 1 && scalar == Vocabulary.wordStart || done == 0 && piece.count < 3 { continue }
                    for token in tokens[String(piece)] ?? [] { result[token] = false }
                }
            }
        }
        return result
    }

    private static func spelling(_ text: String) -> [Unicode.Scalar] {
        text.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace)
            .flatMap { [Vocabulary.wordStart] + Array($0.unicodeScalars) }
    }

    private static func string(_ scalars: ArraySlice<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(scalars)) }
}
