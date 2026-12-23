import Testing
@testable import ParakeetCore

struct GreedyDecoderTests {
    private func say(_ token: Int, for duration: Int) -> Decision { Decision(token: token, probability: 0.9, duration: duration) }

    @Test func jumpsByTheDuration() throws {
        var writer = ScriptedWriter(frames: 10, decisions: [0: [say(1, for: 3)], 3: [say(GreedyDecoder.blank, for: 4)], 7: [say(2, for: 1)]])
        let tokens = try GreedyDecoder.tokens(from: &writer)
        #expect(tokens.map(\.id) == [1, 2])
        #expect(tokens.map(\.start) == [0, 7])
        #expect(tokens.map(\.end) == [3, 8])
        // The model hears of every token, but never of the blanks in between.
        #expect(writer.written == [GreedyDecoder.blank, 1, 2])
    }

    @Test func writesSeveralTokensAtOneMoment() throws {
        var writer = ScriptedWriter(frames: 3, decisions: [1: [say(3, for: 0), say(4, for: 0), say(5, for: 1)]])
        #expect(try GreedyDecoder.tokens(from: &writer).map(\.id) == [3, 4, 5])
    }

    @Test func alwaysGoesOn() throws {
        // A blank that lasts no time, and a model that repeats itself without end.
        var still = ScriptedWriter(frames: 5, decisions: [0: [say(GreedyDecoder.blank, for: 0)]])
        #expect(try GreedyDecoder.tokens(from: &still).isEmpty)
        var stuck = ScriptedWriter(frames: 2, decisions: [0: Array(repeating: say(1, for: 0), count: 100)])
        #expect(try GreedyDecoder.tokens(from: &stuck).count == 10)
    }

    @Test func writesNothingForNothing() throws {
        var writer = ScriptedWriter(frames: 0, decisions: [:])
        #expect(try GreedyDecoder.tokens(from: &writer).isEmpty)
    }

    @Test func usesTheDictionary() throws {
        let unsure = Decision(token: 9, probability: 0.5, duration: 2) { [(token: 9, score: 10), (token: 6, score: 7)] }
        var writer = ScriptedWriter(frames: 4, decisions: [0: [unsure]])
        #expect(try GreedyDecoder.tokens(from: &writer).map(\.id) == [9])
        writer = ScriptedWriter(frames: 4, decisions: [0: [unsure]])
        #expect(try GreedyDecoder.tokens(from: &writer, bias: DictionaryBias(["Kubernetes"], vocabulary: words)).map(\.id) == [6])
        #expect(writer.written.last == 6)
    }
}
