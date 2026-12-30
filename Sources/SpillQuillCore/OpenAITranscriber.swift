import Foundation

public struct OpenAITranscriber: Transcribing {
    /// OpenAI's limit for one file.
    static let maximumFileSize = 25 * 1024 * 1024

    private let connection: VendorConnection

    public init(keyStore: any APIKeyStoring) {
        connection = VendorConnection(keyStore: keyStore)
    }

    init(connection: VendorConnection) {
        self.connection = connection
    }

    public func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        try await transcription(fileAt: url, options: options).text
    }

    public func transcription(fileAt url: URL, options: TranscriptionOptions) async throws -> Transcription {
        try Task.checkCancellation()
        let key = try connection.usableKey()
        let size = try VendorConnection.fileSize(of: url, limit: Self.maximumFileSize)

        var form = MultipartForm()
        form.fields.append(("model", "gpt-transcribe"))
        // One invalid hint would make OpenAI reject the whole recording.
        form.fields += options.keywords.compactMap { try? Validation.term($0) }.map { ("keywords[]", $0) }
        form.fields += options.languages.compactMap { try? Validation.language($0) }.map { ("languages[]", $0) }

        let (data, status) = try await connection.post(
            URL(string: "https://api.openai.com/v1/audio/transcriptions")!,
            headers: ["Authorization": "Bearer \(key)", "Content-Type": form.contentType], audioSize: size,
            isFinal: { data, status in status == 429 && Self.isOutOfCredit(data) }
        ) { try form.write(audioAt: url, to: $0) }

        if status == 429, Self.isOutOfCredit(data) { throw TranscriptionError.noCredit }
        try VendorConnection.check(status)
        struct Success: Decodable { let text: String }
        /// Empty or missing when OpenAI is not sure. Read on its own, so that it can never cost the transcript.
        struct Spoken: Decodable {
            struct Language: Decodable { let code: String }
            let languages: [Language]
        }
        let decoder = JSONDecoder()
        return Transcription(
            text: try VendorConnection.speech(try? decoder.decode(Success.self, from: data).text),
            languages: (try? decoder.decode(Spoken.self, from: data))?.languages.map(\.code) ?? []
        )
    }

    /// Checks a key the user typed, before it is saved.
    public static func test(key: String) async throws {
        try await test(
            key: key, session: VendorConnection.privateSession,
            temporaryDirectory: FileManager.default.temporaryDirectory
        )
    }

    static func test(key: String, session: URLSession, temporaryDirectory: URL) async throws {
        try await VendorConnection.test(key: key, session: session, temporaryDirectory: temporaryDirectory) {
            OpenAITranscriber(connection: $0)
        }
    }

    private static func isOutOfCredit(_ data: Data) -> Bool {
        let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let error = body?["error"] as? [String: Any] else { return false }
        return [error["code"], error["type"]].contains { $0 as? String == "insufficient_quota" }
    }
}
