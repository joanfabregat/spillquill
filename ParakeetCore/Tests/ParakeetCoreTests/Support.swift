import Foundation
@testable import ParakeetCore

let words = Vocabulary(pieces: [
    0: "<unk>", 1: "▁hello", 2: "▁world", 3: "▁good", 4: "bye", 5: ".", 6: "▁Kub", 7: "ern", 8: "etes", 9: "▁cube", 10: "▁G", 11: "▁T",
    12: "ian", 13: "o", 14: "▁g", 15: "▁",
])

/// A tone where someone speaks, and silence elsewhere. The times are in seconds.
func sound(_ length: Double, silent: [ClosedRange<Double>] = []) -> [Float] {
    (0..<Int(length * Double(Audio.rate))).map { index in
        let time = Double(index) / Double(Audio.rate)
        return silent.contains { $0.contains(time) } ? 0 : Float(sin(time * 2_000)) / 5
    }
}

/// Writes what it was told to, one decision after the other.
struct ScriptedWriter: Writer {
    var frames: Int
    var decisions: [Int: [Decision]]
    var written: [Int] = []

    mutating func wrote(_ token: Int) { written.append(token) }

    mutating func decision(at frame: Int) -> Decision {
        guard var next = decisions[frame], !next.isEmpty else { return Decision(token: GreedyDecoder.blank, probability: 1, duration: 1) }
        defer { decisions[frame] = next }
        return next.removeFirst()
    }
}

/// Hears a word every half second wherever there is sound, except in the places it is deaf to.
struct FakeListener: Listener {
    var limit = 30 * Audio.rate
    let vocabulary = words
    var hear: @Sendable (ArraySlice<Float>) -> [Token]

    func tokens(in samples: ArraySlice<Float>, bias _: DictionaryBias?) -> [Token] { hear(samples) }
}
