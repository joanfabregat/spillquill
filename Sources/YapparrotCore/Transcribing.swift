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
    public var errorDescription: String? {
        switch self {
        case .missingAPIKey: "There is no OpenAI API key. Enter yours in Settings."
        case .invalidAPIKey: "OpenAI did not accept your API key. Check it in Settings."
        case .accessDenied:
            "OpenAI refused access. Check that your API key is allowed to transcribe audio and that OpenAI is "
                + "available in your country."
        case .noCredit: "Your OpenAI account has no credit left. Add credit on OpenAI’s website, then try again."
        case .rateLimited: "OpenAI is receiving too many requests from your account. Wait a minute, then try again."
        case .noNetwork: "OpenAI could not be reached. Check your internet connection, then try again."
        case .timedOut: "OpenAI took too long to answer. Try again in a moment."
        case .recordingTooLarge: "The recording is too long to send. Make shorter recordings."
        case .noSpeech: "No speech was heard. Check your microphone, then try again."
        case .requestRejected:
            "OpenAI could not process this recording. Check your vocabulary and languages in Settings, then try again."
        case .serverProblem(let status): "OpenAI is having a problem (error \(status)). Try again in a few minutes."
        case .unexpectedResponse: "OpenAI sent an answer that Yapparrot does not understand. Try again in a moment."
        case .unreadableRecording:
            "The recording could not be prepared for sending. It may be damaged, or your disk may be full."
        }
    }
}
