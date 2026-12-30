import AVFoundation
import Foundation
import Testing
@testable import SpillQuillCore

extension NetworkTests {
struct GeminiTranscriberTests {
    private let files: TemporaryDirectory
    private let uploads: TemporaryDirectory

    init() throws {
        files = try TemporaryDirectory()
        uploads = try TemporaryDirectory()
    }

    private func transcribe(
        _ answer: StubProtocol.Answer, audio: Data = Data("audio".utf8), options: TranscriptionOptions = .init()
    ) async throws -> String {
        let connection = VendorConnection(
            keyStore: FakeKeyStore(), session: StubProtocol.session(answering: answer), temporaryDirectory: uploads.url
        )
        return try await GeminiTranscriber(connection: connection)
            .transcribe(fileAt: files.file("a.m4a", audio), options: options)
    }

    private static let hello = #"""
        {"status":"completed","steps":[{"type":"thought"},{"type":"model_output","content":[{"type":"text","text":"Hello"}]}]}
        """#

    @Test func sendsTheDocumentedRequest() async throws {
        let audio = Data((0..<2_000_000).map { UInt8(truncatingIfNeeded: $0) })
        let options = TranscriptionOptions(languages: ["en", "fr", "eo"], keywords: ["Zoë \"Z\""])
        #expect(try await transcribe(.http(200, Self.hello), audio: audio, options: options) == "Hello")

        let sent = try #require(StubProtocol.received.first)
        #expect(sent.request.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/interactions")
        #expect(sent.request.value(forHTTPHeaderField: "x-goog-api-key") == "test-key")
        let body = try #require(try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        #expect(body["model"] as? String == "gemini-transcribe-1")
        #expect(body["store"] as? Bool == false)
        let input = try #require((body["input"] as? [[String: String]])?.first)
        #expect(input["mime_type"] == "audio/m4a")
        #expect(Data(base64Encoded: try #require(input["data"])) == audio)
        let generation = try #require(body["generation_config"] as? [String: Any])
        let config = try #require(generation["transcription_config"] as? [String: Any])
        #expect((config["mode"] as? [String: String]) == ["type": "verbatim"])
        #expect((config["language_codes"] as? [String]) == ["en-US", "fr-FR"])
        #expect((config["custom_vocabulary"] as? [String]) == ["Zoë \"Z\""])
        #expect(uploads.contents.isEmpty)
    }

    @Test(arguments: [
        (400, #"[{"error":{"details":[{"reason":"API_KEY_INVALID"}]}}]"#, TranscriptionError.invalidAPIKey),
        (400, "", .requestRejected),
        (403, "", .accessDenied),
        (429, "", .rateLimited),
        (200, #"{"status":"completed"}"#, .noSpeech),
        (200, #"{"status":"failed"}"#, .unexpectedResponse),
        (200, "not JSON", .unexpectedResponse),
    ])
    func mapsAnswers(status: Int, body: String, expected: TranscriptionError) async {
        await #expect(throws: expected) { try await transcribe(.http(status, body)) }
        #expect(uploads.contents.isEmpty)
    }

    @Test func knowsGooglesNamesForLanguages() {
        #expect(GeminiTranscriber.locale(for: "es") == "es-ES")
        #expect(GeminiTranscriber.locale(for: "zh") == "cmn-Hans-CN")
        #expect(GeminiTranscriber.locale(for: "no") == "nb-NO")
        #expect(GeminiTranscriber.locale(for: "br") == nil)
        #expect(GeminiTranscriber.locale(for: "et") == "et-EE")
        #expect(GeminiTranscriber.locale(for: "ne") == "ne-NP")
        for locale in TranscriptionLanguage.codes.compactMap(GeminiTranscriber.locale) {
            #expect(!locale.hasSuffix("-"))
        }
    }

    @Test func acceptsAnHourOfAudio() {
        // Measured with the recorder's settings: 24 kHz mono AAC at 32 kbit/s.
        #expect(GeminiTranscriber.maximumFileSize > 14_766_729)
        // As text, and with room for the vocabulary, it still has to fit in 20 MB.
        #expect(GeminiTranscriber.maximumFileSize * 4 / 3 < 19_900_000)
    }
}

struct MicrosoftTranscriberTests {
    private let files: TemporaryDirectory
    private let uploads: TemporaryDirectory

    init() throws {
        files = try TemporaryDirectory()
        uploads = try TemporaryDirectory()
    }

    private func transcribe(
        _ answer: StubProtocol.Answer, endpoint: String = "westeurope", options: TranscriptionOptions = .init()
    ) async throws -> String {
        let connection = VendorConnection(
            keyStore: FakeKeyStore(), session: StubProtocol.session(answering: answer), temporaryDirectory: uploads.url
        )
        return try await MicrosoftTranscriber(connection: connection, endpoint: { endpoint })
            .transcribe(fileAt: files.file("a.ogg"), options: options)
    }

    @Test func sendsTheDocumentedRequest() async throws {
        let options = TranscriptionOptions(languages: ["fr"], keywords: ["SpillQuill"])
        let text = try await transcribe(
            .http(200, #"{"combinedPhrases":[{"text":"Hello"}],"phrases":[]}"#), options: options
        )
        #expect(text == "Hello")
        let sent = try #require(StubProtocol.received.first)
        #expect(sent.request.url == MicrosoftTranscriber.address(from: "westeurope"))
        #expect(sent.request.value(forHTTPHeaderField: "Ocp-Apim-Subscription-Key") == "test-key")
        let type = try #require(sent.request.value(forHTTPHeaderField: "Content-Type"))
        let parts = try #require(FormPart.parse(sent.body, contentType: type))
        #expect(parts.map(\.name) == ["definition", "audio"])
        let definition = try #require(try JSONSerialization.jsonObject(with: parts[0].body) as? [String: Any])
        #expect((definition["enhancedMode"] as? [String: Any])?["model"] as? String == "MAI-Transcribe-2.5")
        #expect((definition["locales"] as? [String]) == ["fr"])
        #expect((definition["phraseList"] as? [String: [String]]) == ["phrases": ["SpillQuill"]])
        #expect(definition["profanityFilterMode"] as? String == "None")
        #expect(parts[1].filename == "recording.ogg")
        #expect(uploads.contents.isEmpty)
    }

    @Test func readsTheLanguages() async throws {
        let body = #"{"combinedPhrases":[{"text":"Hello"}],"phrases":[{"locale":"en-US"},{"locale":"en-US"},{}]}"#
        let connection = VendorConnection(
            keyStore: FakeKeyStore(), session: StubProtocol.session(answering: .http(200, body)),
            temporaryDirectory: uploads.url
        )
        let result = try await MicrosoftTranscriber(connection: connection, endpoint: { "westeurope" })
            .transcription(fileAt: files.file("a.ogg"), options: .init())
        #expect(result == Transcription(text: "Hello", languages: ["en"]))
    }

    @Test func namesNoLanguageWhenThereAreSeveral() async throws {
        _ = try await transcribe(
            .http(200, #"{"combinedPhrases":[{"text":"Hello"}]}"#), options: .init(languages: ["en", "fr"])
        )
        #expect(StubProtocol.received.first.map { $0.body.range(of: Data("locales".utf8)) == nil } == true)
    }

    @Test func mapsAnswers() async {
        for (status, body, expected) in [
            (401, "", TranscriptionError.invalidAPIKey), (400, "", .requestRejected),
            (200, #"{"combinedPhrases":[]}"#, .noSpeech), (200, "{}", .unexpectedResponse),
        ] {
            await #expect(throws: expected) { try await transcribe(.http(status, body)) }
        }
        #expect(uploads.contents.isEmpty)
    }

    /// The key and the recording go to this address, so it must be Microsoft's.
    @Test(arguments: [
        ("West Europe ", nil), ("", nil), ("https://example.com", nil),
        ("https://example.com/.cognitiveservices.azure.com", nil), ("http://me.cognitiveservices.azure.com", nil),
        ("https://me@evil.cognitiveservices.azure.com", nil), ("cognitiveservices.azure.com.example.com", nil),
        (" WestEurope\n", "westeurope.api.cognitive.microsoft.com"),
        ("https://me.cognitiveservices.azure.com/", "me.cognitiveservices.azure.com"),
        ("me-2.services.ai.azure.com", "me-2.services.ai.azure.com"),
    ] as [(String, String?)])
    func acceptsOnlyMicrosoftsAddresses(typed: String, host: String?) {
        #expect(MicrosoftTranscriber.address(from: typed)?.host == host)
    }

    @Test func refusesAnotherAddressBeforeSending() async {
        await #expect(throws: TranscriptionError.invalidEndpoint) {
            try await transcribe(.never, endpoint: "https://example.com")
        }
        #expect(StubProtocol.received.isEmpty)
    }
}
}

@MainActor
struct VendorChoiceTests {
    private let storage: TemporaryDefaults

    init() throws { storage = try TemporaryDefaults() }

    @Test func startsWithTheFirstThatIsReady() {
        #expect(VendorChoice(ready: [], defaults: storage.defaults).current == nil)
        #expect(VendorChoice(ready: [.google, .openAI], defaults: storage.defaults).current == .openAI)
    }

    @Test func keepsTheChoice() {
        let choice = VendorChoice(ready: [.openAI], defaults: storage.defaults)
        choice.add(.parakeet)
        #expect(choice.current == .openAI)
        choice.select(.parakeet)
        #expect(VendorChoice(ready: [.openAI, .parakeet], defaults: storage.defaults).current == .parakeet)
    }

    /// Somebody who chose to keep their voice on the Mac must not end up sending it to a company.
    @Test func neverReplacesAMissingVendorByItself() {
        VendorChoice(ready: [.openAI, .parakeet], defaults: storage.defaults).select(.parakeet)
        let choice = VendorChoice(ready: [.openAI], defaults: storage.defaults)
        #expect(choice.current == nil)
        choice.select(.openAI)
        #expect(choice.current == .openAI)
    }

    @Test func removingMovesToTheAnnouncedVendor() {
        let choice = VendorChoice(ready: [.openAI, .google], defaults: storage.defaults)
        #expect(choice.next(without: .google) == .openAI)
        #expect(choice.next(without: .openAI) == .google)
        choice.remove(.openAI)
        #expect(choice.current == .google)
        choice.remove(.google)
        #expect(choice.current == nil)
        choice.add(.microsoft)
        #expect(choice.current == .microsoft)
    }

    @Test func usesTheChosenVendorAndNamesItInErrors() async throws {
        let choice = VendorChoice(ready: [.openAI, .google], defaults: storage.defaults)
        let transcriber = ChosenVendorTranscriber(choice: choice, transcribers: [
            .openAI: FakeTranscriber { "from OpenAI" },
            .google: FakeTranscriber { throw TranscriptionError.rateLimited },
        ])
        let file = URL(filePath: "/dev/null/a.m4a")
        #expect(try await transcriber.transcribe(fileAt: file, options: .init()) == "from OpenAI")
        choice.select(.google)
        let error = VendorError(vendor: .google, reason: .rateLimited)
        #expect(error.localizedDescription.hasPrefix("Google is receiving"))
        await #expect(throws: error) { try await transcriber.transcribe(fileAt: file, options: .init()) }
        choice.select(nil)
        await #expect(throws: TranscriptionError.missingAPIKey) {
            try await transcriber.transcribe(fileAt: file, options: .init())
        }
    }
}
