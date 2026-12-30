import Foundation

/// Cuts text into the pieces that SpillCheck reads, and puts its answers back together. Does the same as the
/// tokenizer the model was trained with, from the same `tokenizer.json`: byte pairs, merged in a fixed order.
struct Tokenizer: Sendable {
    /// The number of each single byte.
    private let bytes: [Int32]
    /// Which two pieces make which larger one. The lower the number of the larger piece, the earlier it is made.
    private let merges: [Pair: Int32]
    /// The bytes of each piece.
    private let pieces: [Int32: Data]
    /// Marks such as "<|im_end|>", which are never cut.
    private let marks: [String: Int32]
    private let markPattern: NSRegularExpression
    private let wordPattern: NSRegularExpression

    private struct Pair: Hashable {
        let left, right: Int32
    }

    private struct File: Decodable {
        struct Mark: Decodable {
            let id: Int32
            let content: String
        }
        struct Model: Decodable {
            let vocab: [String: Int32]
            let merges: [[String]]
        }
        let added_tokens: [Mark]
        let model: Model
    }

    init(contentsOf url: URL) throws {
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url, options: .mappedIfSafe))
        let vocabulary = file.model.vocab
        func number(_ piece: String) throws -> Int32 {
            guard let number = vocabulary[piece] else { throw CocoaError(.fileReadCorruptFile) }
            return number
        }
        let letters = Self.letters
        bytes = try letters.map { try number(String($0)) }

        var merges: [Pair: Int32] = [:]
        merges.reserveCapacity(file.model.merges.count)
        var last: Int32 = -1
        for merge in file.model.merges {
            guard merge.count == 2 else { throw CocoaError(.fileReadCorruptFile) }
            let merged = try number(merge[0] + merge[1])
            // The order of the merges is the order of the numbers, so it does not have to be kept.
            guard merged > last else { throw CocoaError(.fileReadCorruptFile) }
            last = merged
            merges[Pair(left: try number(merge[0]), right: try number(merge[1]))] = merged
        }
        self.merges = merges

        let values = Dictionary(uniqueKeysWithValues: letters.enumerated().map { ($1, UInt8($0)) })
        var pieces: [Int32: Data] = [:]
        pieces.reserveCapacity(vocabulary.count)
        for (piece, number) in vocabulary { pieces[number] = Data(piece.unicodeScalars.compactMap { values[$0] }) }
        for mark in file.added_tokens { pieces[mark.id] = Data(mark.content.utf8) }
        self.pieces = pieces
        marks = Dictionary(uniqueKeysWithValues: file.added_tokens.map { ($0.content, $0.id) })
        markPattern = try NSRegularExpression(
            pattern: marks.keys.map(NSRegularExpression.escapedPattern).joined(separator: "|")
        )
        // From the file, but with the white space of Unicode, because `\s` means a little less here.
        let space = #"\p{White_Space}"#
        wordPattern = try NSRegularExpression(
            pattern: #"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?[\p{L}\p{M}]+|\p{N}"#
                + #"| ?[^\#(space)\p{L}\p{M}\p{N}]+[\r\n]*|\#(space)*[\r\n]+|\#(space)+(?!\P{White_Space})|\#(space)+"#
        )
    }

    func encode(_ text: String) -> [Int32] {
        var result: [Int32] = []
        var rest = text.startIndex
        for match in markPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), let mark = marks[String(text[range])] else { continue }
            result += encode(words: text[rest..<range.lowerBound])
            result.append(mark)
            rest = range.upperBound
        }
        return result + encode(words: text[rest...])
    }

    func decode(_ numbers: [Int32]) -> String {
        String(decoding: numbers.reduce(into: Data()) { $0 += pieces[$1] ?? Data() }, as: UTF8.self)
    }

    private func encode(words text: Substring) -> [Int32] {
        let text = text.precomposedStringWithCanonicalMapping as NSString
        return wordPattern.matches(in: text as String, range: NSRange(location: 0, length: text.length))
            .flatMap { encode(word: text.substring(with: $0.range)) }
    }

    private func encode(word: String) -> [Int32] {
        var result = word.utf8.map { bytes[Int($0)] }
        while true {
            var next: Int32?
            for index in result.indices.dropLast() {
                if let merged = merges[Pair(left: result[index], right: result[index + 1])], merged < next ?? .max {
                    next = merged
                }
            }
            guard let next else { return result }
            var merged: [Int32] = []
            var index = 0
            while index < result.count {
                if index + 1 < result.count, merges[Pair(left: result[index], right: result[index + 1])] == next {
                    merged.append(next)
                    index += 2
                } else {
                    merged.append(result[index])
                    index += 1
                }
            }
            result = merged
        }
    }

    /// The file writes each byte as a visible letter: itself if it is one, or else one of the letters from 256 on.
    private static let letters: [Unicode.Scalar] = {
        var next: UInt32 = 256
        return (0...255).map { byte in
            if (33...126).contains(byte) || (161...172).contains(byte) || (174...255).contains(byte) {
                return Unicode.Scalar(UInt8(byte))
            }
            defer { next += 1 }
            return Unicode.Scalar(next)!
        }
    }()
}
