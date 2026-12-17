import Foundation
import Security
import Testing
@testable import SpillQuillCore

@Test func everyErrorHasItsOwnMessage() {
    let transcription: [TranscriptionError] = [
        .missingAPIKey, .invalidAPIKey, .accessDenied, .noCredit, .rateLimited, .noNetwork, .timedOut,
        .recordingTooLarge, .noSpeech, .requestRejected, .serverProblem(status: 500), .unexpectedResponse,
        .unreadableRecording, .invalidEndpoint, .modelProblem,
    ]
    let settings: [SettingsError] = [
        .emptyTerm, .termHasForbiddenCharacters, .invalidLanguage("xx"), .emptyReplacement,
    ]
    let messages = transcription.compactMap(\.errorDescription) + settings.compactMap(\.errorDescription)
    #expect(messages.count == transcription.count + settings.count)
    #expect(Set(messages).count == messages.count)
}

// The Keychain itself is not tested: it would show dialogs. A blank key is refused before reaching it.
@Test func keychainStoreRefusesABlankKey() {
    #expect(throws: TranscriptionError.missingAPIKey) {
        try KeychainAPIKeyStore(service: "spillquill-tests").save(" \n")
    }
}

@Test func keychainErrorsExplainThemselves() {
    #expect(KeychainError(status: errSecAuthFailed).localizedDescription.hasPrefix("The Keychain"))
}
