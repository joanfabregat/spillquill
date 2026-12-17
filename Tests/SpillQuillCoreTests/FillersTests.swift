import Testing
@testable import SpillQuillCore

struct FillersTests {
    @Test(arguments: [
        ("Uh, I think we should go.", "I think we should go."),
        ("I think, uh, we should go.", "I think we should go."),
        ("I think uh we should go.", "I think we should go."),
        ("I think uh, we should go.", "I think we should go."),
        ("We should go, uh.", "We should go."),
        ("We should go uh", "We should go"),
        ("We left. Uh, then we came back.", "We left. Then we came back."),
        ("We left. Uh. We came back.", "We left. We came back."),
        ("Is it ready, uh?", "Is it ready?"),
        ("Uh, um, uhm, yes, hmm, it is.", "Yes it is."),
        ("Euh, je pense que, euh, c'est bon.", "Je pense que c'est bon."),
        ("uh", ""), ("Uh.", ""), ("", ""),
        // Not fillers.
        ("Uh-huh, that is right.", "Uh-huh, that is right."),
        ("The umbrella is 5 mm thick.", "The umbrella is 5 mm thick."),
        ("She studied at UH in Houston.", "She studied at UH in Houston."),
        ("Nothing to change here,  at all.", "Nothing to change here,  at all."),
    ]) func removesOnlyFillers(text: String, expected: String) {
        #expect(Fillers.remove(from: text, languages: ["en", "fr"]) == expected)
    }

    @Test func keepsTheGermanAndPortugueseWord() {
        let german = "Wir treffen uns um acht Uhr, äh, am Bahnhof."
        #expect(Fillers.remove(from: german, languages: ["de"]) == "Wir treffen uns um acht Uhr am Bahnhof.")
        #expect(Fillers.remove(from: german) == "Wir treffen uns um acht Uhr am Bahnhof.")
        let portuguese = "Eu tenho um cachorro e um gato em casa."
        #expect(Fillers.remove(from: portuguese) == portuguese)
        #expect(Fillers.remove(from: "I think, um, we should go home now.") == "I think we should go home now.")
    }

    @MainActor @Test func canBeTurnedOff() throws {
        let storage = try TemporaryDefaults()
        #expect(AppSettings(defaults: storage.defaults).transcriptionOptions.leavesOutFillers)
        AppSettings(defaults: storage.defaults).setLeavesOutFillers(false)
        #expect(!AppSettings(defaults: storage.defaults).transcriptionOptions.leavesOutFillers)
    }
}
