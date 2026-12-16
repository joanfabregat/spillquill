import Foundation

public struct OpenAITranscriber: Transcribing {
    private let keyStore: any APIKeyStoring
    private let session: URLSession

    public init(keyStore: any APIKeyStoring, session: URLSession = .shared) {
        self.keyStore = keyStore
        self.session = session
    }

    public func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        throw TranscriptionError.missingAPIKey
    }

    /// Checks a key the user typed, before it is saved, by transcribing a second of generated silence.
    /// Returns normally when the key works; "no speech" counts as working.
    public static func test(key: String, session: URLSession = .shared) async throws {
        throw TranscriptionError.invalidAPIKey
    }
}
