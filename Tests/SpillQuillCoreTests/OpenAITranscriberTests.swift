import Foundation
import Testing
@testable import SpillQuillCore

/// These share one stub, so they must not run at the same time.
@Suite(.serialized, .timeLimit(.minutes(1)))
enum NetworkTests {}

extension NetworkTests {
struct OpenAITranscriberTests {
    private let audio: TemporaryDirectory
    private let uploads: TemporaryDirectory

    init() throws {
        audio = try TemporaryDirectory()
        uploads = try TemporaryDirectory()
    }

    private func transcriber(_ answer: StubProtocol.Answer, key: String? = "test-key") -> OpenAITranscriber {
        OpenAITranscriber(connection: VendorConnection(
            keyStore: FakeKeyStore(key: key), session: StubProtocol.session(answering: answer),
            temporaryDirectory: uploads.url, retryDelay: .zero
        ))
    }

    private func sentParts() throws -> [FormPart] {
        let sent = try #require(StubProtocol.received.first)
        let contentType = try #require(sent.request.value(forHTTPHeaderField: "Content-Type"))
        return try #require(FormPart.parse(sent.body, contentType: contentType))
    }

    @Test func sendsTheDocumentedRequest() async throws {
        let bytes = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0) })
        let file = try audio.file("private name.m4a", bytes)
        let options = TranscriptionOptions(languages: ["en", "fr"], keywords: ["SpillQuill", "Zoë \"Z\" C++"])

        let text = try await transcriber(.http(200, #"{"text":"Hello"}"#)).transcribe(fileAt: file, options: options)

        #expect(text == "Hello")
        #expect(StubProtocol.received.count == 1)
        let request = try #require(StubProtocol.received.first?.request)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/audio/transcriptions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")

        let parts = try sentParts()
        #expect(parts.map(\.name) == ["model", "keywords[]", "keywords[]", "languages[]", "languages[]", "file"])
        #expect(parts.dropLast().map(\.text) == ["gpt-transcribe", "SpillQuill", "Zoë \"Z\" C++", "en", "fr"])
        let sentFile = try #require(parts.last)
        #expect(sentFile.filename == "recording.m4a")
        #expect(sentFile.headers["Content-Type"] == "audio/mp4")
        #expect(sentFile.body == bytes)
        #expect(uploads.contents.isEmpty)
    }

    @Test(arguments: [
        (#"{"text":"Hello","languages":[{"code":"en"},{"code":"fr"}]}"#, ["en", "fr"]),
        (#"{"text":"Hello","languages":[]}"#, []),
        (#"{"text":"Hello"}"#, []),
        // Not what the documentation says, but no reason to lose the text.
        (#"{"text":"Hello","languages":["en"]}"#, []),
    ])
    func readsTheLanguages(body: String, expected: [String]) async throws {
        let result = try await transcriber(.http(200, body))
            .transcription(fileAt: audio.file("a.m4a"), options: TranscriptionOptions())
        #expect(result == Transcription(text: "Hello", languages: expected))
    }

    @Test func omitsEmptyHints() async throws {
        _ = try await transcriber(.http(200, #"{"text":"Hello"}"#))
            .transcribe(fileAt: audio.file("a.m4a"), options: TranscriptionOptions())
        #expect(try sentParts().map(\.name) == ["model", "file"])
    }

    @Test func dropsHintsThatOpenAIWouldReject() async throws {
        let options = TranscriptionOptions(
            languages: ["english", "en"], keywords: ["<b>", "two\r\nlines", " ", "SpillQuill"]
        )
        _ = try await transcriber(.http(200, #"{"text":"Hello"}"#))
            .transcribe(fileAt: audio.file("a.m4a"), options: options)
        #expect(try sentParts().dropLast().map(\.text) == ["gpt-transcribe", "SpillQuill", "en"])
    }

    @Test(arguments: [
        (401, "", TranscriptionError.invalidAPIKey),
        (403, "", .accessDenied),
        (429, #"{"error":{"code":"insufficient_quota","type":"other"}}"#, .noCredit),
        (429, #"{"error":{"code":null,"type":"insufficient_quota"}}"#, .noCredit),
        (429, #"{"error":{"code":"rate_limit_exceeded","type":"requests"}}"#, .rateLimited),
        (429, "not JSON", .rateLimited),
        (413, "", .recordingTooLarge),
        (400, "", .requestRejected),
        (404, "", .requestRejected),
        (500, "", .serverProblem(status: 500)),
        (503, "", .serverProblem(status: 503)),
        (200, "not JSON", .unexpectedResponse),
        (200, #"{"words":[]}"#, .unexpectedResponse),
        (200, #"{"text":" \n"}"#, .noSpeech),
        (200, #"{"text":""}"#, .noSpeech),
    ])
    func mapsAnswers(status: Int, body: String, expected: TranscriptionError) async throws {
        let file = try audio.file("a.m4a")
        await #expect(throws: expected) {
            try await transcriber(.http(status, body)).transcribe(fileAt: file, options: TranscriptionOptions())
        }
        // Only these may pass by themselves, and they are tried again just once.
        let isTransient = expected == .rateLimited || status >= 500
        #expect(StubProtocol.received.count == (isTransient ? 2 : 1))
        #expect(uploads.contents.isEmpty)
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, TranscriptionError.noNetwork, 1),
        (.cannotFindHost, .noNetwork, 1),
        (.dnsLookupFailed, .noNetwork, 1),
        (.networkConnectionLost, .noNetwork, 2),
        (.timedOut, .timedOut, 2),
        (.badServerResponse, .unexpectedResponse, 1),
    ])
    func mapsConnectionProblems(code: URLError.Code, expected: TranscriptionError, attempts: Int) async throws {
        let file = try audio.file("a.m4a")
        await #expect(throws: expected) {
            try await transcriber(.failure(code)).transcribe(fileAt: file, options: TranscriptionOptions())
        }
        #expect(StubProtocol.received.count == attempts)
        #expect(uploads.contents.isEmpty)
    }

    @Test func cancellingStopsTheRequestAndCleansUp() async throws {
        let file = try audio.file("a.m4a")
        let transcriber = transcriber(.never)
        let task = Task { try await transcriber.transcribe(fileAt: file, options: TranscriptionOptions()) }
        while StubProtocol.received.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(uploads.contents.count == 1)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(uploads.contents.isEmpty)
    }

    @Test func neverFollowsRedirects() async throws {
        let file = try audio.file("a.m4a")
        let elsewhere = try #require(URL(string: "https://example.com/"))
        await #expect(throws: TranscriptionError.unexpectedResponse) {
            try await transcriber(.redirect(to: elsewhere))
                .transcribe(fileAt: file, options: TranscriptionOptions())
        }
        #expect(StubProtocol.received.map(\.request.url?.host) == ["api.openai.com"])
    }

    @Test func checksTheSizeBeforeSending() async throws {
        let file = try audio.file("a.m4a")
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(OpenAITranscriber.maximumFileSize) + 1)
        try handle.close()
        await #expect(throws: TranscriptionError.recordingTooLarge) {
            try await transcriber(.never).transcribe(fileAt: file, options: TranscriptionOptions())
        }
        #expect(StubProtocol.received.isEmpty)
    }

    @Test func refusesMissingAndEmptyFiles() async throws {
        for file in [audio.url.appending(path: "missing.m4a"), try audio.file("empty.m4a", Data())] {
            await #expect(throws: TranscriptionError.unreadableRecording) {
                try await transcriber(.never).transcribe(fileAt: file, options: TranscriptionOptions())
            }
        }
        #expect(StubProtocol.received.isEmpty)
    }

    @Test(arguments: [
        (nil, TranscriptionError.missingAPIKey), (" \n", .missingAPIKey), ("two\nlines", .invalidAPIKey),
    ] as [(String?, TranscriptionError)])
    func refusesUnusableKeys(key: String?, expected: TranscriptionError) async throws {
        let file = try audio.file("a.m4a")
        await #expect(throws: expected) {
            try await transcriber(.never, key: key).transcribe(fileAt: file, options: TranscriptionOptions())
        }
        #expect(StubProtocol.received.isEmpty)
    }

    @Test(arguments: [#"{"text":""}"#, #"{"text":"Thank you."}"#])
    func keyTestSendsASecondOfSilence(answer: String) async throws {
        let session = StubProtocol.session(answering: .http(200, answer))
        try await OpenAITranscriber.test(key: " typed-key\n", session: session, temporaryDirectory: uploads.url)

        let request = try #require(StubProtocol.received.first?.request)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer typed-key")
        let file = try #require(try sentParts().last)
        #expect(file.filename == "recording.wav")
        #expect(file.headers["Content-Type"] == "audio/wav")
        #expect(file.body.count == 44 + 32_000)
        #expect(file.body.starts(with: Data("RIFF".utf8)))
        #expect(uploads.contents.isEmpty)
    }

    @Test func keyTestReportsABadKey() async throws {
        let session = StubProtocol.session(answering: .http(401, ""))
        await #expect(throws: TranscriptionError.invalidAPIKey) {
            try await OpenAITranscriber.test(key: "wrong", session: session, temporaryDirectory: uploads.url)
        }
        #expect(uploads.contents.isEmpty)
    }

    @Test func defaultSessionKeepsNothing() {
        let configuration = VendorConnection.privateSession.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
    }
}
}
