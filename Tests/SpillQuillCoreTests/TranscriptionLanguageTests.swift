import Foundation
import Testing
@testable import SpillQuillCore

struct TranscriptionLanguageTests {
    private let english = Locale(identifier: "en_US")

    @Test func everyCodeIsValidAndNamed() throws {
        #expect(Set(TranscriptionLanguage.codes).count == TranscriptionLanguage.codes.count)
        for code in TranscriptionLanguage.codes {
            #expect(try Validation.language(code) == code)
            #expect(TranscriptionLanguage.name(of: code, in: english).lowercased() != code)
        }
    }

    @Test(arguments: ["fr", "fren", "francais", "Français", " FRENCH "])
    func findsFrench(query: String) {
        #expect(TranscriptionLanguage.search(query, in: english).first == "fr")
    }

    @Test func listsAllOrNothing() {
        #expect(TranscriptionLanguage.search("", in: english).count == TranscriptionLanguage.codes.count)
        #expect(TranscriptionLanguage.search("zzzz", in: english).isEmpty)
    }
}
