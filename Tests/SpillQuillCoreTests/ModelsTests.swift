import Testing
@testable import SpillQuillCore

@Test func optionsDefaultToNoHints() {
    #expect(TranscriptionOptions().languages.isEmpty)
    #expect(TranscriptionOptions().keywords.isEmpty)
}
