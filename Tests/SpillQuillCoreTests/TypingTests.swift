import Foundation
import Testing
@testable import SpillQuillCore

struct TypingTests {
    @Test(arguments: LetterLayout.allCases) func hasEveryLetterOnce(layout: LetterLayout) {
        let letters = layout.rows(.letters).joined().filter { $0.first!.isLetter }
        #expect(letters.sorted() == "abcdefghijklmnopqrstuvwxyz".map(String.init))
    }

    @Test(arguments: [LetterPage.letters, .numbers, .symbols], LetterLayout.currencies)
    func fitsTenKeysInARow(page: LetterPage, currency: String) {
        for layout in LetterLayout.allCases {
            let rows = layout.rows(page, currency: currency)
            #expect(rows.count == 3)
            #expect(rows[0].count <= 10 && rows[1].count <= 10 && rows[2].count <= 7)
            #expect(Set(rows.joined()).count == rows.joined().count)
        }
    }

    @Test(arguments: [
        (["fr-FR"], LetterLayout.azerty), (["fr"], .azerty), (["fr-BE", "en"], .azerty), (["fr-CA"], .qwerty),
        (["fr-CH"], .qwerty), (["en-FR", "fr-FR"], .qwerty), ([], .qwerty),
    ]) func suggestsALayout(languages: [String], expected: LetterLayout) {
        #expect(LetterLayout.suggested(for: languages) == expected)
    }

    @Test func offersFrenchAccentsFirst() {
        #expect(KeyAlternatives.of("e").prefix(3) == ["é", "è", "ê"])
        #expect(KeyAlternatives.of("c").first == "ç")
        #expect(KeyAlternatives.of("o").contains("œ"))
        #expect(KeyAlternatives.of("€") == ["$", "£", "¥"])
        #expect(KeyAlternatives.of("k").isEmpty)
        #expect(Typing.capital("œ") == "Œ" && Typing.capital("ß") == "ẞ")
    }

    @Test(arguments: [
        (nil, true), ("", true), ("Hello", false), ("Hello ", false), ("Hello.", false), ("Hello. ", true),
        ("Really?  ", true), ("Hello.\n", true), ("Hello\n", true), ("Hello\n ", true), ("“Hello.” ", true),
        ("Hello, ", false), ("  ", true),
    ] as [(String?, Bool)]) func capitalizesSentences(before: String?, expected: Bool) {
        #expect(Typing.startsWithCapital(after: before, .sentences) == expected)
    }

    @Test func followsTheFieldsCapitals() {
        #expect(!Typing.startsWithCapital(after: nil, .none))
        #expect(Typing.startsWithCapital(after: "ab", .all))
        #expect(Typing.startsWithCapital(after: "Jean ", .words))
        #expect(!Typing.startsWithCapital(after: "Jean", .words))
    }

    @Test(arguments: [
        ("Hello ", true), ("Hello", false), ("Hello  ", false), ("Hello. ", false), (" ", false), (nil, false), ("(yes) ", true),
    ] as [(String?, Bool)]) func endsASentenceWithTwoSpaces(before: String?, expected: Bool) {
        #expect(Typing.spaceEndsSentence(after: before) == expected)
    }

    @Test(arguments: [
        ("one two", 3), ("one two  ", 5), ("one", 3), ("", 1), (nil, 1), ("  ", 2),
    ] as [(String?, Int)]) func measuresTheLastWord(before: String?, expected: Int) {
        #expect(Typing.lastWordLength(in: before) == expected)
    }
}
