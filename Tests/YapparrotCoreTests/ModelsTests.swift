import Testing
@testable import YapparrotCore

@Test func optionsDefaultToNoHints() {
    #expect(TranscriptionOptions().languages.isEmpty)
    #expect(TranscriptionOptions().keywords.isEmpty)
}
