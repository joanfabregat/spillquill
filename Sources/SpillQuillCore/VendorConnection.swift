import Foundation

/// What every online vendor needs: the key, a private connection, and the same names for the same problems.
struct VendorConnection: Sendable {
    /// Keeps no cache, cookies or credentials.
    static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }()

    let keyStore: any APIKeyStoring
    var session = privateSession
    var temporaryDirectory = FileManager.default.temporaryDirectory
    /// How long one attempt may take in all, from the size of the audio.
    var deadline: @Sendable (Int) -> Duration = { VendorConnection.deadline(audioSize: $0) }
    /// How long to wait before the second attempt, unless the vendor asks for longer.
    var retryDelay = Duration.seconds(1)

    /// A vendor that asks for a longer wait than this is not asked again by itself: the user can retry later.
    static let longestRetryDelay = Duration.seconds(5)

    /// Half a minute for a short dictation. An hour of audio, about 14 MB, gets a little over a minute and a half.
    static func deadline(audioSize: Int) -> Duration {
        .seconds(min(30 + 5 * Double(audioSize) / 1_000_000, 120))
    }

    /// The longest time without any data moving. Vendors can be silent while they transcribe, which takes them longer
    /// for a long recording.
    static func idleTimeout(audioSize: Int) -> TimeInterval {
        min(30 + 2 * Double(audioSize) / 1_000_000, 60)
    }

    func usableKey() throws -> String {
        let key = try keyStore.read()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else { throw TranscriptionError.missingAPIKey }
        // Anything else cannot be sent in a header, so it cannot be a real key.
        guard key.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { throw TranscriptionError.invalidAPIKey }
        return key
    }

    static func fileSize(of url: URL, limit: Int) throws -> Int {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? Int, size > 0 else { throw TranscriptionError.unreadableRecording }
        guard size <= limit else { throw TranscriptionError.recordingTooLarge }
        return size
    }

    private struct Answer {
        let data: Data
        let status: Int
        /// In seconds, when the vendor says so.
        let retryAfter: Int?

        /// Too many requests, or a problem on the vendor's side. Both often pass quickly.
        var isTransient: Bool { status == 429 || (500..<600).contains(status) }
    }

    /// The connection broke off. Unlike having no connection at all, this is worth another try.
    private struct ConnectionLost: Error {}

    /// Writes the body to a temporary file, sends it, and deletes it again. Sends it once more after a problem that
    /// may pass by itself, unless `isFinal` recognizes the answer as one that will not change.
    func post(
        _ url: URL, headers: [String: String], audioSize: Int,
        isFinal: (Data, Int) -> Bool = { _, _ in false }, writeBody: (URL) throws -> Void
    ) async throws -> (Data, Int) {
        let body = temporaryFile("upload")
        defer { try? FileManager.default.removeItem(at: body) }
        do {
            try writeBody(body)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw TranscriptionError.unreadableRecording
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.timeoutInterval = Self.idleTimeout(audioSize: audioSize)
        let deadline = self.deadline(audioSize)

        var delay = retryDelay
        do {
            let answer = try await attempt(request, body: body, deadline: deadline)
            guard answer.isTransient, !isFinal(answer.data, answer.status) else { return (answer.data, answer.status) }
            if let seconds = answer.retryAfter { delay = max(delay, .seconds(seconds)) }
            guard delay <= Self.longestRetryDelay else { return (answer.data, answer.status) }
        } catch TranscriptionError.timedOut {
            // Once more, below.
        } catch is ConnectionLost {
            // Once more, below.
        }
        try await Task.sleep(for: delay)
        do {
            let answer = try await attempt(request, body: body, deadline: deadline)
            return (answer.data, answer.status)
        } catch is ConnectionLost {
            throw TranscriptionError.noNetwork
        }
    }

    /// The timeout of a request starts again whenever some data moves, so a slow trickle could go on for days.
    /// The deadline does not.
    private func attempt(_ request: URLRequest, body: URL, deadline: Duration) async throws -> Answer {
        try await withThrowingTaskGroup(of: Answer.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await upload(request, body: body) }
            group.addTask {
                try await Task.sleep(for: deadline)
                throw TranscriptionError.timedOut
            }
            guard let answer = try await group.next() else { throw CancellationError() }
            return answer
        }
    }

    func temporaryFile(_ purpose: String) -> URL {
        temporaryDirectory.appending(path: "spillquill-\(purpose)-\(UUID().uuidString)")
    }

    private func upload(_ request: URLRequest, body: URL) async throws -> Answer {
        do {
            let (data, response) = try await session.upload(for: request, fromFile: body, delegate: RedirectRefuser())
            guard let response = response as? HTTPURLResponse else { throw TranscriptionError.unexpectedResponse }
            return Answer(
                data: data, status: response.statusCode,
                retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) }
            )
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw CancellationError()
            case .timedOut:
                throw TranscriptionError.timedOut
            case .networkConnectionLost:
                throw ConnectionLost()
            case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive,
                 // Typical of a Wi-Fi sign-in page that stands between the user and the vendor.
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

    /// Throws unless the status means success.
    static func check(_ status: Int) throws {
        switch status {
        case 200..<300: break
        case 401: throw TranscriptionError.invalidAPIKey
        case 403: throw TranscriptionError.accessDenied
        case 413: throw TranscriptionError.recordingTooLarge
        case 429: throw TranscriptionError.rateLimited
        case 400..<500: throw TranscriptionError.requestRejected
        case 500..<600: throw TranscriptionError.serverProblem(status: status)
        default: throw TranscriptionError.unexpectedResponse
        }
    }

    static func speech(_ text: String?) throws -> String {
        guard let text else { throw TranscriptionError.unexpectedResponse }
        guard text.contains(where: { !$0.isWhitespace }) else { throw TranscriptionError.noSpeech }
        return text
    }

    /// Checks a key the user typed, before it is saved, by transcribing a second of generated silence.
    /// Returns normally when the key works; "no speech" counts as working.
    static func test(
        key: String, session: URLSession, temporaryDirectory: URL,
        transcriber: (VendorConnection) -> any Transcribing
    ) async throws {
        let connection = VendorConnection(
            keyStore: TypedKey(key: key), session: session, temporaryDirectory: temporaryDirectory
        )
        let silence = connection.temporaryFile("silence").appendingPathExtension("wav")
        defer { try? FileManager.default.removeItem(at: silence) }
        do {
            try PrivateFiles.createFile(silence, contents: silentWAV())
        } catch {
            throw TranscriptionError.unreadableRecording
        }
        do {
            _ = try await transcriber(connection).transcribe(fileAt: silence, options: TranscriptionOptions())
        } catch TranscriptionError.noSpeech {}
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

/// The endpoints never redirect. Following one could hand the key and the audio to somebody else.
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
