import Foundation

public protocol Transcribing: Sendable {
    /// Returns the raw transcript. Throws `TranscriptionError`, or `CancellationError` when cancelled.
    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String
}

/// Everything that can go wrong, each with its own plain-language message.
/// Never carries the API key, audio or transcript text.
public enum TranscriptionError: Error, Equatable, Sendable {
    case missingAPIKey
    case invalidAPIKey
    case accessDenied
    case noCredit
    case rateLimited
    case noNetwork
    case timedOut
    case recordingTooLarge
    case noSpeech
    case requestRejected
    case serverProblem(status: Int)
    case unexpectedResponse
    case unreadableRecording
}

extension TranscriptionError: LocalizedError {
    public var errorDescription: String? { "The transcription failed." }
}
