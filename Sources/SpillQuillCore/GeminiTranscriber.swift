import Foundation

/// Google's Gemini Transcribe 1.
public struct GeminiTranscriber: Transcribing {
    /// Google accepts requests of 20 MB. The audio grows by a third when it is written as text. An hour, the longest
    /// recording, is just under 14.8 MB, and the rest of the request needs some room too.
    static let maximumFileSize = 14_900_000
    static let maximumTerms = 1_000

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

        let (data, status) = try await connection.post(
            URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!,
            headers: ["x-goog-api-key": key, "Content-Type": "application/json"], audioSize: size
        ) { try Self.writeBody(audioAt: url, options: options, to: $0) }

        // Google answers 400, not 401, when the key is wrong.
        if status == 400, data.range(of: Data("API_KEY_INVALID".utf8)) != nil {
            throw TranscriptionError.invalidAPIKey
        }
        try VendorConnection.check(status)
        // Google names the language only for single words with their times, which SpillQuill does not ask for.
        return Transcription(text: try VendorConnection.speech(Self.text(in: data)))
    }

    public static func test(key: String) async throws {
        try await test(
            key: key, session: VendorConnection.privateSession,
            temporaryDirectory: FileManager.default.temporaryDirectory
        )
    }

    static func test(key: String, session: URLSession, temporaryDirectory: URL) async throws {
        try await VendorConnection.test(key: key, session: session, temporaryDirectory: temporaryDirectory) {
            GeminiTranscriber(connection: $0)
        }
    }

    // MARK: - Request

    private struct Settings: Encodable {
        struct Transcription: Encodable {
            struct Mode: Encodable { let type: String }
            let mode: Mode
            let language_codes: [String]
            let custom_vocabulary: [String]
        }
        let transcription_config: Transcription
    }

    private static func writeBody(audioAt audio: URL, options: TranscriptionOptions, to destination: URL) throws {
        let settings = Settings(transcription_config: .init(
            // The other mode follows instructions that it hears, instead of writing them down.
            mode: .init(type: "verbatim"),
            language_codes: options.languages.compactMap(locale),
            custom_vocabulary: Array(options.keywords.prefix(maximumTerms))
        ))
        let type = audio.pathExtension.lowercased() == "wav" ? "audio/wav" : "audio/m4a"
        // Google keeps requests for weeks unless "store" is false.
        var start = Data(#"{"model":"gemini-transcribe-1","store":false,"generation_config":"#.utf8)
        start += try JSONEncoder().encode(settings)
        start += Data(#","input":[{"type":"audio","mime_type":"\#(type)","data":""#.utf8)

        let input = try FileHandle(forReadingFrom: audio)
        defer { try? input.close() }
        try PrivateFiles.createFile(destination, contents: start)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        try output.seekToEnd()
        // Only a multiple of three bytes can be converted piece by piece.
        while let chunk = try input.read(upToCount: 3 << 18), !chunk.isEmpty {
            try Task.checkCancellation()
            try output.write(contentsOf: chunk.base64EncodedData())
        }
        try output.write(contentsOf: Data(#""}]}"#.utf8))
    }

    /// Google's own list, with one region for each language.
    private static let locales = """
        af-ZA am-ET ar-EG as-IN az-AZ be-BY bg-BG bn-BD bs-BA ca-ES cs-CZ da-DK de-DE el-GR en-US es-ES \
        et-EE fa-IR fi-FI fr-FR gl-ES gu-IN ha-NG he-IL hi-IN hr-HR hu-HU hy-AM id-ID is-IS it-IT ja-JP jv-ID \
        ka-GE kk-KZ km-KH kn-IN ko-KR ky-KG ln-CD lt-LT lv-LV mk-MK ml-IN mn-MN mr-IN ms-MY mt-MT my-MM \
        ne-NP nl-NL or-IN pa-IN pl-PL pt-BR ro-RO ru-RU sd-Arab-IN sk-SK sl-SI sr-RS sv-SE sw-KE te-IN tg-TJ \
        th-TH tr-TR uk-UA uz-UZ vi-VN
        """.split(separator: " ").map(String.init)

    /// Google wants a region with each language. Returns nil for languages it does not list.
    static func locale(for code: String) -> String? {
        switch code {
        case "zh": "cmn-Hans-CN"
        case "no", "nn": "nb-NO"
        case "tl": "fil-PH"
        default: locales.first { $0.hasPrefix("\(code)-") }
        }
    }

    // MARK: - Answer

    private static func text(in data: Data) -> String? {
        struct Answer: Decodable {
            struct Step: Decodable {
                struct Content: Decodable {
                    let type: String
                    let text: String?
                }
                let type: String
                let content: [Content]?
            }
            let status: String?
            let steps: [Step]?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), answer.status == "completed" else {
            return nil
        }
        // No steps at all is how silence looks.
        return (answer.steps ?? []).filter { $0.type == "model_output" }
            .flatMap { $0.content ?? [] }.filter { $0.type == "text" }.compactMap(\.text).joined()
    }
}
