import Foundation
import Testing
@testable import SpillQuillCore

extension NetworkTests {
/// The deadline and the second attempt, which all online vendors share.
struct VendorConnectionTests {
    private static let hello = StubProtocol.Answer.http(200, #"{"text":"Hello"}"#)

    private let audio: TemporaryDirectory
    private let uploads: TemporaryDirectory

    init() throws {
        audio = try TemporaryDirectory()
        uploads = try TemporaryDirectory()
    }

    private func transcribe(
        _ session: URLSession, deadline: Duration = .seconds(30), retryDelay: Duration = .zero
    ) async throws -> String {
        let connection = VendorConnection(
            keyStore: FakeKeyStore(), session: session, temporaryDirectory: uploads.url,
            deadline: { _ in deadline }, retryDelay: retryDelay
        )
        return try await OpenAITranscriber(connection: connection)
            .transcribe(fileAt: audio.file("a.m4a"), options: TranscriptionOptions())
    }

    @Test func givesUpAtTheDeadline() async {
        await #expect(throws: TranscriptionError.timedOut) {
            try await transcribe(StubProtocol.session(answering: .never), deadline: .milliseconds(100))
        }
        #expect(StubProtocol.received.count == 2)
        #expect(uploads.contents.isEmpty)
    }

    @Test func theSecondAttemptHasItsOwnDeadline() async throws {
        let session = StubProtocol.session(answering: .never, Self.hello)
        #expect(try await transcribe(session, deadline: .milliseconds(500)) == "Hello")
        #expect(StubProtocol.received.count == 2)
        #expect(uploads.contents.isEmpty)
    }

    @Test(arguments: [
        StubProtocol.Answer.http(503, ""), .http(429, ""), .failure(.networkConnectionLost), .failure(.timedOut),
    ])
    func recoversFromAProblemThatPasses(first: StubProtocol.Answer) async throws {
        #expect(try await transcribe(StubProtocol.session(answering: first, Self.hello)) == "Hello")
        try #require(StubProtocol.received.count == 2)
        // The whole recording again.
        #expect(StubProtocol.received[0].body == StubProtocol.received[1].body)
        #expect(!StubProtocol.received[1].body.isEmpty)
        #expect(uploads.contents.isEmpty)
    }

    @Test func neverSendsARefusedKeyAgain() async {
        await #expect(throws: TranscriptionError.invalidAPIKey) {
            try await transcribe(StubProtocol.session(answering: .http(401, ""), Self.hello))
        }
        #expect(StubProtocol.received.count == 1)
    }

    @Test func waitsAsLongAsTheVendorAsks() async throws {
        let session = StubProtocol.session(answering: .http(429, "", headers: ["Retry-After": "1"]), Self.hello)
        let start = ContinuousClock.now
        #expect(try await transcribe(session) == "Hello")
        #expect(start.duration(to: .now) >= .seconds(1))
    }

    @Test func doesNotWaitForLong() async {
        let session = StubProtocol.session(answering: .http(429, "", headers: ["Retry-After": "60"]), Self.hello)
        await #expect(throws: TranscriptionError.rateLimited) { try await transcribe(session) }
        #expect(StubProtocol.received.count == 1)
    }

    @Test func canBeCancelledBeforeTheSecondAttempt() async throws {
        let session = StubProtocol.session(answering: .http(503, ""), Self.hello)
        let task = Task { try await transcribe(session, retryDelay: .seconds(5)) }
        while StubProtocol.received.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(StubProtocol.received.count == 1)
        #expect(uploads.contents.isEmpty)
    }

    @Test func longerRecordingsGetMoreTime() {
        #expect(VendorConnection.deadline(audioSize: 0) == .seconds(30))
        #expect(VendorConnection.deadline(audioSize: 10_000_000) == .seconds(80))
        #expect(VendorConnection.deadline(audioSize: 250_000_000) == .seconds(120))
        #expect(VendorConnection.idleTimeout(audioSize: 0) == 30)
        #expect(VendorConnection.idleTimeout(audioSize: 250_000_000) == 60)
    }
}
}
