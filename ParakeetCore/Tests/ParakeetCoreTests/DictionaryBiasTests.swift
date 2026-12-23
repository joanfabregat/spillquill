import Testing
@testable import ParakeetCore

struct DictionaryBiasTests {
    private let blank = GreedyDecoder.blank

    @Test func needsAUsableWord() {
        #expect(DictionaryBias([], vocabulary: words) == nil)
        #expect(DictionaryBias(["ab", "  "], vocabulary: words) == nil)
    }

    @Test func continuesAWordThatWasStarted() throws {
        var bias = try #require(DictionaryBias(["Kubernetes"], vocabulary: words))
        // "ern" helps only after "Kub".
        #expect(bias.choice(insteadOf: 5, blank: blank, among: [(5, 3), (7, 0)]) == 5)
        bias.wrote(6)
        #expect(bias.choice(insteadOf: 5, blank: blank, among: [(5, 3), (7, 0)]) == 7)
        bias.wrote(7)
        #expect(bias.choice(insteadOf: 5, blank: blank, among: [(5, 3), (8, 0)]) == 8)
    }

    @Test func doesNotOvertakeWhatIsClearlyHeard() throws {
        let bias = try #require(DictionaryBias(["Kubernetes"], vocabulary: words))
        #expect(bias.choice(insteadOf: 9, blank: blank, among: [(9, 10), (6, 5)]) == 9)
        // Nor does it know more than the candidates.
        #expect(bias.choice(insteadOf: 9, blank: blank, among: []) == 9)
    }

    @Test func startsWithASingleLetterOnlyInPlaceOfAnother() throws {
        let bias = try #require(DictionaryBias(["Giano"], vocabulary: words))
        #expect(bias.choice(insteadOf: 11, blank: blank, among: [(11, 5), (10, 3)]) == 10)
        #expect(bias.choice(insteadOf: 1, blank: blank, among: [(1, 5), (10, 3)]) == 1)
        #expect(bias.choice(insteadOf: blank, blank: blank, among: [(blank, 5), (10, 3)]) == blank)
        #expect(bias.choice(insteadOf: 14, blank: blank, among: [(14, 5), (10, 3)]) == 14)
    }
}
