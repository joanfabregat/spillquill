import Foundation

public struct OpenAITranscriber: Transcribing {
    /// OpenAI's limit for one file.
    static let maximumFileSize = 25 * 1024 * 1024

    /// Keeps no cache, cookies or credentials.
    @usableFromInline static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }()

    private let keyStore: any APIKeyStoring
    private let session: URLSession
    private let temporaryDirectory: URL

    public init(keyStore: any APIKeyStoring, session: URLSession = OpenAITranscriber.privateSession) {
        self.init(keyStore: keyStore, session: session, temporaryDirectory: FileManager.default.temporaryDirectory)
    }

    init(keyStore: any APIKeyStoring, session: URLSession, temporaryDirectory: URL) {
        self.keyStore = keyStore
        self.session = session
        self.temporaryDirectory = temporaryDirectory
    }

    public func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        try Task.checkCancellation()
        let key = try usableKey()
        let size = try Self.fileSize(of: url)

        var form = MultipartForm()
        form.fields.append(("model", "gpt-transcribe"))
        // One invalid hint would make OpenAI reject the whole recording.
        form.fields += options.keywords.compactMap { try? Validation.term($0) }.map { ("keywords[]", $0) }
        form.fields += options.languages.compactMap { try? Validation.language($0) }.map { ("languages[]", $0) }

        let body = temporaryDirectory.appending(path: "yapparrot-upload-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: body) }
        do {
            try form.write(audioAt: url, to: body)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw TranscriptionError.unreadableRecording
        }

        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/audio/transcriptions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        // Counts time without any data moving. Longer recordings take OpenAI longer: up to about five minutes.
        request.timeoutInterval = 60 + 10 * Double(size) / 1_000_000

        let (data, response) = try await upload(request, body: body)
        return try Self.text(from: data, response: response)
    }

    /// Checks a key the user typed, before it is saved, by transcribing a second of generated silence.
    /// Returns normally when the key works; "no speech" counts as working.
    public static func test(key: String, session: URLSession = OpenAITranscriber.privateSession) async throws {
        try await test(key: key, session: session, temporaryDirectory: FileManager.default.temporaryDirectory)
    }

    static func test(key: String, session: URLSession, temporaryDirectory: URL) async throws {
        let silence = temporaryDirectory.appending(path: "yapparrot-silence-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: silence) }
        do {
            try PrivateFiles.createFile(silence, contents: silentWAV())
        } catch {
            throw TranscriptionError.unreadableRecording
        }
        let transcriber = OpenAITranscriber(
            keyStore: TypedKey(key: key), session: session, temporaryDirectory: temporaryDirectory
        )
        do {
            _ = try await transcriber.transcribe(fileAt: silence, options: TranscriptionOptions())
        } catch TranscriptionError.noSpeech {}
    }

    private func usableKey() throws -> String {
        let key = try keyStore.read()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else { throw TranscriptionError.missingAPIKey }
        // Anything else cannot be sent in a header, so it cannot be a real key.
        guard key.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { throw TranscriptionError.invalidAPIKey }
        return key
    }

    private static func fileSize(of url: URL) throws -> Int {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? Int, size > 0 else { throw TranscriptionError.unreadableRecording }
        guard size <= maximumFileSize else { throw TranscriptionError.recordingTooLarge }
        return size
    }

    private func upload(_ request: URLRequest, body: URL) async throws -> (Data, URLResponse) {
        do {
            return try await session.upload(for: request, fromFile: body, delegate: RedirectRefuser())
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw CancellationError()
            case .timedOut:
                throw TranscriptionError.timedOut
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive,
                 // Typical of a Wi-Fi sign-in page that stands between the user and OpenAI.
                 .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                throw TranscriptionError.noNetwork
            default:
                throw TranscriptionError.unexpectedResponse
            }
        } catch let error as CancellationError {
            throw error
        } catch {
            throw TranscriptionError.unexpectedResponse
        }
    }

    private static func text(from data: Data, response: URLResponse) throws -> String {
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw TranscriptionError.unexpectedResponse
        }
        switch status {
        case 200..<300: break
        case 401: throw TranscriptionError.invalidAPIKey
        case 403: throw TranscriptionError.accessDenied
        case 413: throw TranscriptionError.recordingTooLarge
        case 429: throw isOutOfCredit(data) ? TranscriptionError.noCredit : .rateLimited
        case 400..<500: throw TranscriptionError.requestRejected
        case 500..<600: throw TranscriptionError.serverProblem(status: status)
        default: throw TranscriptionError.unexpectedResponse
        }

        struct Success: Decodable { let text: String }
        guard let text = try? JSONDecoder().decode(Success.self, from: data).text else {
            throw TranscriptionError.unexpectedResponse
        }
        guard text.contains(where: { !$0.isWhitespace }) else { throw TranscriptionError.noSpeech }
        return text
    }

    private static func isOutOfCredit(_ data: Data) -> Bool {
        let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let error = body?["error"] as? [String: Any] else { return false }
        return [error["code"], error["type"]].contains { $0 as? String == "insufficient_quota" }
    }

    /// One second of 16 kHz, 16-bit mono silence.
    private static func silentWAV() -> Data {
        let sampleRate: UInt32 = 16_000
        let audioSize = sampleRate * 2
        var data = Data()
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(36 + audioSize)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16)) // Size of this section
        append(UInt16(1)) // PCM
        append(UInt16(1)) // Channels
        append(sampleRate)
        append(audioSize) // Bytes per second
        append(UInt16(2)) // Bytes per sample
        append(UInt16(16)) // Bits per sample
        data.append(contentsOf: "data".utf8)
        append(audioSize)
        data.append(Data(count: Int(audioSize)))
        return data
    }
}

/// The endpoint never redirects. Following one could hand the key and the audio to somebody else.
private final class RedirectRefuser: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}

/// A key that has not been saved yet.
private struct TypedKey: APIKeyStoring {
    let key: String

    func read() throws -> String? { key }
    func save(_ key: String) throws {}
    func delete() throws {}
}
