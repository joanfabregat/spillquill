import Testing
@testable import ParakeetCore

struct SpellingTests {
    @Test(arguments: [
        ("The postGRESQL migration, and postgresql.", ["PostgreSQL"], "The PostgreSQL migration, and PostgreSQL."),
        ("A grenoble, pas à Grenobles.", ["Grenoble"], "A Grenoble, pas à Grenobles."),
        ("Ask steve jobs about it.", ["Steve Jobs", "Jobs"], "Ask Steve Jobs about it."),
        // Left alone: no capitals of its own.
        ("Kubectl is here.", ["kubectl"], "Kubectl is here."),
        // Signs that mean something in a search pattern.
        ("I use c++ and $1.", ["C++", "$1A"], "I use C++ and $1."),
        ("élodie et l'été", ["Élodie"], "Élodie et l'été"),
        ("Nothing to do.", [""], "Nothing to do."),
    ])
    func restores(_ text: String, _ keywords: [String], _ expected: String) {
        #expect(Spelling.restore(keywords, in: text) == expected)
    }
}
