import Testing
@testable import SpillQuillCore

struct ReplacementsTests {
    private func apply(_ pairs: [(String, String)], to text: String) -> String {
        Replacements.apply(pairs.map { Replacement(heard: $0.0, wanted: $0.1) }, to: text)
    }

    @Test(arguments: [
        // Whole words only, whatever the case.
        ("kelp", "Kelp", "KELP, kelp's kelping skelp kelp2 kelp.", "Kelp, Kelp's kelping skelp kelp2 Kelp."),
        ("cafe", "X", "café cafe", "café X"),
        ("caf", "X", "café cafe\u{301}", "café café"),
        ("ÉTÉ", "summer", "un été étés", "un summer étés"),
        ("cafe\u{301}", "bar", "Café", "bar"),
        // Phrases, with any spacing.
        ("spill  quill", "SpillQuill", "spill quill, Spill\n quill, spill quills", "SpillQuill, SpillQuill, spill quills"),
        // Nothing is special in either text.
        ("C++", "Swift", "I like c++, C++ and C++.", "I like Swift, Swift and Swift."),
        (".net", "$1 \\0 $0", "use .NET now", "use $1 \\0 $0 now"),
        ("a.c", "X", "abc a.c", "abc X"),
        ("\\E(", "X", "a \\E( b", "a X b"),
        ("…", "...", "well… yes", "well... yes"),
        // Scripts written without spaces.
        ("東京", "Tokyo", "私は東京へ", "私はTokyoへ"),
        // Cannot feed itself.
        ("a", "a a", "a a", "a a a a"),
        ("  ", "X", "a  b", "a  b"),
    ])
    func replaces(heard: String, wanted: String, text: String, expected: String) {
        #expect(apply([(heard, wanted)], to: text) == expected)
    }

    @Test(arguments: [
        ("so um yes", "so yes"), ("um yes", "yes"), ("yes um", "yes"), ("yes um, no", "yes, no"),
        ("so um um yes", "so yes"), ("um um", ""), ("(um yes) “um no”", "(yes) “no”"),
        ("one\num two", "one\ntwo"),
        ("umbrella um", "umbrella"), ("keep  this um gap", "keep  this gap"),
    ])
    func removesWithoutLeavingGaps(text: String, expected: String) {
        #expect(apply([("um", "")], to: text) == expected)
    }

    @Test func appliesInOrderOnceEach() {
        #expect(apply([("a", "b"), ("b", "c"), ("c", "a")], to: "a b c") == "a a a")
        #expect(apply([("b", "c"), ("a", "b")], to: "a b") == "b c")
    }
}
