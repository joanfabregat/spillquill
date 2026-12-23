import Foundation

/// The pieces of words that the model writes with. "▁" starts a word.
struct Vocabulary: Sendable {
    static let wordStart: Unicode.Scalar = "\u{2581}"
    let pieces: [Int: String]

    init(pieces: [Int: String]) {
        // Such as "<unk>": marks for the model itself, never text.
        self.pieces = pieces.filter { !($0.value.hasPrefix("<") && $0.value.hasSuffix(">")) }.mapValues { piece in
            // The published word list has a space instead.
            piece.hasPrefix(" ") ? String(Self.wordStart) + piece.dropFirst() : piece
        }
    }

    init(contentsOf url: URL) throws {
        let names = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        self.init(pieces: Dictionary(uniqueKeysWithValues: names.compactMap { key, value in Int(key).map { ($0, value) } }))
    }

    func text(_ tokens: [Int]) -> String {
        tokens.compactMap { pieces[$0] }.joined()
            .replacingOccurrences(of: String(Self.wordStart), with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    func startsWord(_ token: Int) -> Bool { pieces[token]?.unicodeScalars.first == Self.wordStart }
}
