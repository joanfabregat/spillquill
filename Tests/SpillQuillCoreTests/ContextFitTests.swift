import Testing
@testable import SpillQuillCore

struct ContextFitTests {
    private func fit(_ text: String, after before: String?) -> String { ContextFit.fit(text, after: before) }

    @Test func leavesTheTextAloneWhenNothingIsKnown() {
        #expect(fit("the end.", after: nil) == "the end.")
        #expect(fit("", after: "abc") == "")
    }

    @Test func addsASpaceAfterAWordOrAPunctuationMark() {
        #expect(fit("Then we left.", after: "ime.") == " Then we left.")
        #expect(fit("and then.", after: "ord") == " and then.")
        #expect(fit("and then.", after: "rd,") == " and then.")
        #expect(fit("Hello.", after: "it ") == "Hello.")
        #expect(fit("Hello.", after: "\n") == "Hello.")
        #expect(fit("hello", after: "(") == "hello")
        #expect(fit("Hello", after: "«") == "Hello")
        #expect(fit(", and then.", after: "ord") == ", and then.")
    }

    @Test func capitalizesAtTheStartOfASentence() {
        #expect(fit("then we left.", after: "") == "Then we left.")
        #expect(fit("then we left.", after: "e. ") == "Then we left.")
        #expect(fit("then we left.", after: "e?") == " Then we left.")
        #expect(fit("then we left.", after: "a\n") == "Then we left.")
        #expect(fit("then we left.", after: " ") == "Then we left.")
        #expect(fit("éric est là.", after: "") == "Éric est là.")
    }

    @Test func lowercasesCommonWordsThatContinueASentence() {
        #expect(fit("The cat sat.", after: "ve ") == "the cat sat.")
        #expect(fit("Et puis.", after: "ui,") == " et puis.")
        #expect(fit("C'est fini.", after: "rs ") == "c'est fini.")
        #expect(fit("L’heure.", after: "de ") == "l’heure.")
    }

    @Test func keepsNamesAndCapitalsThatContinueASentence() {
        #expect(fit("I think so.", after: "nd ") == "I think so.")
        #expect(fit("Paris is nice.", after: "nd ") == "Paris is nice.")
        #expect(fit("THE END.", after: "nd ") == "THE END.")
        #expect(fit("Sie kommen.", after: "nd ") == "Sie kommen.")
        #expect(fit("SpillQuill works.", after: "nd ") == "SpillQuill works.")
    }

    @Test func leavesCapitalsAloneAfterSpacesOrSymbolsOfUnknownMeaning() {
        #expect(fit("The end.", after: "   ") == "The end.")
        #expect(fit("The end.", after: "ab)") == " The end.")
    }
}
