import Foundation

/// The part of the engine that hears one piece of a recording. Replaced in tests.
protocol Listener: Sendable {
    /// The longest piece it takes, in samples.
    var limit: Int { get }
    var vocabulary: Vocabulary { get }
    func tokens(in samples: ArraySlice<Float>, bias: DictionaryBias?) throws -> [Token]
}

/// Turns a whole recording into text: cuts it when it is long, and listens again where words seem to be missing.
struct Recognizer<Model: Listener>: Sendable {
    /// 80 ms.
    static var frame: Int { Audio.rate * 2 / 25 }
    /// Shorter than this holds no word.
    private static var shortest: Int { Audio.rate / 10 }
    /// A third one would be a little faster, but takes 30 MB more.
    private static var atOnce: Int { 2 }
    /// Very short recordings give the model little to go on. With some silence around them it makes about half the
    /// mistakes in French. From about 5 seconds on it changes nothing.
    private static var brief: Int { 5 * Audio.rate }
    private static var silence: [Float] { [Float](repeating: 0, count: Audio.rate / 2) }

    let model: Model

    func text(of samples: [Float], keywords: [String] = []) async throws -> String {
        guard samples.count >= Self.shortest else { return "" }
        let samples = samples.count < Self.brief ? Self.silence + samples + Self.silence : samples
        let level = Audio.speechLevel(Audio.loudness(of: samples[...]))
        let pieces = Cutter.pieces(of: samples, limit: model.limit)
        let bias = DictionaryBias(keywords, vocabulary: model.vocabulary)
        let results = try await withThrowingTaskGroup(of: (Int, [Token]).self) { group in
            var results = [[Token]](repeating: [], count: pieces.count)
            for (index, piece) in pieces.enumerated() {
                if index >= Self.atOnce, let (done, tokens) = try await group.next() { results[done] = tokens }
                try Task.checkCancellation()
                group.addTask { (index, try tokens(in: samples, piece: piece, level: level, bias: bias)) }
            }
            for try await (done, tokens) in group { results[done] = tokens }
            return results
        }
        // The model starts each piece as a new text, so they are joined with a space.
        let text = joined(results).map(model.vocabulary.text).filter { !$0.isEmpty }.joined(separator: " ")
        return Spelling.restore(keywords, in: text)
    }

    /// The tokens of one piece, with times counted from the start of the recording.
    private func tokens(in samples: [Float], piece: Cutter.Piece, level: Float, bias: DictionaryBias?) throws -> [Token] {
        guard piece.heard.count >= Self.shortest else { return [] }
        var tokens = try listen(to: samples, in: piece.heard, bias: bias)
        for gap in gaps(in: tokens, of: piece.heard, samples: samples, level: level).reversed() {
            let found = try recover(gap, samples: samples, before: tokens[..<gap.index], after: tokens[gap.index...], bias: bias)
            tokens.insert(contentsOf: found, at: gap.index)
        }
        return words(of: tokens).filter { piece.kept.contains($0[0].start * Self.frame) || piece.heard == piece.kept }.flatMap { $0 }
    }

    private func listen(to samples: [Float], in range: Range<Int>, bias: DictionaryBias?) throws -> [Token] {
        let offset = range.lowerBound / Self.frame
        return try model.tokens(in: samples[range], bias: bias).map {
            Token(id: $0.id, start: $0.start + offset, end: $0.end + offset, probability: $0.probability)
        }
    }

    // MARK: - Listening again

    struct Gap: Equatable {
        /// Where the missing tokens go.
        var index: Int
        var frames: Range<Int>
    }

    /// Stretches of a second or more with speech but without text.
    func gaps(in tokens: [Token], of range: Range<Int>, samples: [Float], level: Float) -> [Gap] {
        let first = range.lowerBound / Self.frame, last = range.upperBound / Self.frame
        let starts = [first] + tokens.map(\.end), ends = tokens.map(\.start) + [last]
        return zip(starts, ends).enumerated().compactMap { index, edge in
            guard edge.1 - edge.0 >= 13 else { return nil }
            // Inside a word nothing is missing.
            if index > 0, index < tokens.count, !model.vocabulary.startsWord(tokens[index].id) { return nil }
            let loudness = Audio.loudness(of: samples[edge.0 * Self.frame..<min(edge.1 * Self.frame, samples.count)])
            // At least half a second of speech.
            guard loudness.count(where: { $0 > level }) >= 25 else { return nil }
            return Gap(index: index, frames: edge.0..<edge.1)
        }
    }

    /// Hears a gap on its own, with a little of what is around it. How much decides whether the model hears anything, so
    /// a few are tried.
    private func recover(
        _ gap: Gap, samples: [Float], before: ArraySlice<Token>, after: ArraySlice<Token>, bias: DictionaryBias?
    ) throws -> [Token] {
        for around in [10, 3, 13] {
            try Task.checkCancellation()
            let from = max(0, gap.frames.lowerBound - around) * Self.frame
            let to = min(samples.count, (gap.frames.upperBound + around) * Self.frame, from + model.limit)
            let heard = words(of: try listen(to: samples, in: from..<to, bias: bias))
            var found = heard.filter { gap.frames.contains($0[0].start) }
            // The words next to the gap may be heard again, a moment earlier or later.
            if let word = found.first, same(word, words(of: Array(before)).last) { found.removeFirst() }
            if let word = found.last, same(word, words(of: Array(after)).first) { found.removeLast() }
            let tokens = found.flatMap { $0 }
            guard !tokens.isEmpty else { continue }
            // Noise gives words too, but the model is not sure of them.
            if tokens.map(\.probability).sorted()[tokens.count / 2] >= 0.7 { return tokens }
        }
        return []
    }

    // MARK: - Words

    private func words(of tokens: [Token]) -> [[Token]] {
        var words: [[Token]] = []
        for token in tokens {
            if words.isEmpty || model.vocabulary.startsWord(token.id) { words.append([token]) } else { words[words.count - 1].append(token) }
        }
        return words
    }

    private func same(_ a: [Token], _ b: [Token]?) -> Bool {
        guard let b else { return false }
        func letters(_ word: [Token]) -> String {
            String(model.vocabulary.text(word.map(\.id)).lowercased().filter { $0.isLetter || $0.isNumber })
        }
        return letters(a) == letters(b)
    }

    /// Leaves out a word that two overlapping pieces both have at the cut.
    private func joined(_ pieces: [[Token]]) -> [[Int]] {
        var result: [[Token]] = []
        for piece in pieces where !piece.isEmpty {
            var words = words(of: piece)
            if let last = result.last.flatMap({ self.words(of: $0).last }), let first = words.first,
               first[0].start - last[last.count - 1].end < 7, first[0].start - last[0].start < 7, same(first, last) {
                words.removeFirst()
            }
            result.append(words.flatMap { $0 })
        }
        return result.map { $0.map(\.id) }
    }
}
