import Foundation
import Testing
@testable import SpillQuillCore

@MainActor
struct AppSettingsTests {
    private let storage: TemporaryDefaults

    init() throws {
        storage = try TemporaryDefaults()
    }

    @Test func survivesARestart() throws {
        let settings = AppSettings(defaults: storage.defaults)
        let replacement = Replacement(heard: "spill quill", wanted: "SpillQuill")
        try settings.setLanguages(["en", "fr"])
        try settings.addTerm("SpillQuill")
        try settings.saveReplacement(replacement)

        let reloaded = AppSettings(defaults: storage.defaults)
        #expect(reloaded.transcriptionOptions == TranscriptionOptions(languages: ["en", "fr"], keywords: ["SpillQuill"]))
        #expect(reloaded.replacements == [replacement])

        reloaded.removeTerm("SpillQuill")
        reloaded.removeReplacement(id: replacement.id)
        try reloaded.setLanguages([])
        let emptied = AppSettings(defaults: storage.defaults)
        #expect(emptied.transcriptionOptions == TranscriptionOptions(keywords: ["SpillQuill"]))
        #expect(emptied.replacements.isEmpty)
    }

    @Test func fitsContextUntilTurnedOff() {
        #expect(AppSettings(defaults: storage.defaults).fitsContext)
        AppSettings(defaults: storage.defaults).setFitsContext(false)
        #expect(!AppSettings(defaults: storage.defaults).fitsContext)
    }

    @Test func correctsTextOnlyAfterItIsTurnedOn() {
        #expect(!AppSettings(defaults: storage.defaults).correctsText)
        AppSettings(defaults: storage.defaults).setCorrectsText(true)
        #expect(AppSettings(defaults: storage.defaults).correctsText)
    }

    @Test func toleratesDamagedData() throws {
        storage.defaults.set(["en", 4, "nonsense", "en"], forKey: "transcriptionLanguages")
        storage.defaults.set(["Good", "<bad>", Date()], forKey: "vocabulary")
        storage.defaults.set(Data("{".utf8), forKey: "replacements")
        let settings = AppSettings(defaults: storage.defaults)
        #expect(settings.languages == ["en"])
        #expect(settings.vocabulary == ["Good"])
        #expect(settings.replacements.isEmpty)

        for key in ["transcriptionLanguages", "vocabulary", "replacements"] { storage.defaults.set(7, forKey: key) }
        #expect(AppSettings(defaults: storage.defaults).transcriptionOptions == TranscriptionOptions(keywords: ["SpillQuill"]))
    }

    @Test func alwaysKnowsItsOwnName() throws {
        let settings = AppSettings(defaults: storage.defaults)
        try settings.addTerm("Zoë")
        #expect(settings.vocabulary == ["Zoë"])
        #expect(settings.transcriptionOptions.keywords == ["Zoë", "SpillQuill"])
        // However the user spells it.
        try settings.addTerm("Spillquill")
        #expect(settings.transcriptionOptions.keywords == ["Zoë", "Spillquill"])
    }

    @Test func tidiesTerms() throws {
        let settings = AppSettings(defaults: storage.defaults)
        for term in ["  Zoë Example \n", "Zoë Example", "zoë example", "C++"] { try settings.addTerm(term) }
        #expect(settings.vocabulary == ["Zoë Example", "zoë example", "C++"])
    }

    @Test(arguments: ["a<b", "a>b", "a\nb", "a\rb", "a\r\nb", "a\tb", "a\u{0}b", "a\u{85}b", "a\u{2028}b"])
    func refusesForbiddenCharacters(term: String) {
        let settings = AppSettings(defaults: storage.defaults)
        #expect(throws: SettingsError.termHasForbiddenCharacters) { try settings.addTerm(term) }
        #expect(settings.vocabulary.isEmpty)
    }

    @Test func putsRemovedItemsBackWhereTheyWere() throws {
        let settings = AppSettings(defaults: storage.defaults)
        for term in ["one", "two", "three"] {
            try settings.addTerm(term)
            try settings.saveReplacement(Replacement(heard: term, wanted: ""))
        }
        let replacement = settings.replacements[1]
        settings.removeTerm("two")
        settings.removeReplacement(id: replacement.id)
        // The second time changes nothing.
        for _ in 1...2 {
            settings.restoreTerm("two", at: 1)
            settings.restoreReplacement(replacement, at: 1)
        }
        settings.restoreTerm("four", at: 9)
        // Added again since, spelled differently.
        settings.restoreTerm("Two", at: 0)
        let reloaded = AppSettings(defaults: storage.defaults)
        #expect(reloaded.vocabulary == ["one", "two", "three", "four"])
        #expect(reloaded.replacements.map(\.heard) == ["one", "two", "three"])
    }

    @Test func refusesABlankTerm() {
        let settings = AppSettings(defaults: storage.defaults)
        #expect(throws: SettingsError.emptyTerm) { try settings.addTerm(" \n ") }
    }

    @Test func validatesLanguages() throws {
        let settings = AppSettings(defaults: storage.defaults)
        try settings.setLanguages([" EN", "fr", "en"])
        #expect(settings.languages == ["en", "fr"])
        for code in ["xx", "eng", "en-US", ""] {
            #expect(throws: SettingsError.invalidLanguage(code)) { try settings.setLanguages(["de", code]) }
        }
        #expect(settings.languages == ["en", "fr"])
        #expect(AppSettings(defaults: storage.defaults).languages == ["en", "fr"])
    }

    @Test func updatesAReplacementInPlace() throws {
        let settings = AppSettings(defaults: storage.defaults)
        var first = Replacement(heard: " one ", wanted: "1")
        try settings.saveReplacement(first)
        try settings.saveReplacement(Replacement(heard: "two", wanted: ""))
        first.wanted = "I"
        try settings.saveReplacement(first)
        #expect(settings.replacements.map(\.heard) == ["one", "two"])
        #expect(settings.replacements.map(\.wanted) == ["I", ""])

        first.heard = "  "
        #expect(throws: SettingsError.emptyReplacement) { try settings.saveReplacement(first) }
        #expect(settings.replacements.map(\.heard) == ["one", "two"])
    }
}
