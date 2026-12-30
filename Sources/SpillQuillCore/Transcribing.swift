import Foundation

public protocol Transcribing: Sendable {
    /// Returns the raw transcript. Throws `TranscriptionError`, or `CancellationError` when cancelled.
    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String
    /// The raw transcript, with the vendor and the languages when those are known.
    func transcription(fileAt url: URL, options: TranscriptionOptions) async throws -> Transcription
}

extension Transcribing {
    public func transcription(fileAt url: URL, options: TranscriptionOptions) async throws -> Transcription {
        Transcription(text: try await transcribe(fileAt: url, options: options), vendor: nil)
    }
}

/// A raw transcript, and who made it.
public struct Transcription: Equatable, Sendable {
    public let text: String
    /// Nil when the transcriber does not know.
    public let vendor: Vendor?
    /// What the vendor says was spoken, as two-letter codes such as "en". Empty when it does not say.
    public let languages: [String]

    /// - Parameter languages: codes such as "en" or "en-US".
    public init(text: String, vendor: Vendor? = nil, languages: [String] = []) {
        self.text = text
        self.vendor = vendor
        self.languages = languages.compactMap { Locale.Language(identifier: $0).languageCode?.identifier }
            .withoutDuplicates()
    }

    func made(by vendor: Vendor) -> Transcription {
        Transcription(text: text, vendor: vendor, languages: languages)
    }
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
    /// Microsoft only: the address of the user's own resource.
    case invalidEndpoint
    /// Parakeet only: the model on this device could not be used.
    case modelProblem
}

extension TranscriptionError: LocalizedError {
    public var errorDescription: String? { message(from: "The transcription service") }

    func message(from vendor: String) -> String {
        switch self {
        case .missingAPIKey: "\(vendor) is not set up. Add your key in Settings."
        case .invalidAPIKey: "\(vendor) did not accept your API key. Check it in Settings."
        case .accessDenied:
            "\(vendor) refused access. Check that your API key is allowed to transcribe audio and that \(vendor) is "
                + "available in your country."
        case .noCredit: "Your \(vendor) account has no credit left. Add credit on their website, then try again."
        case .rateLimited:
            "\(vendor) is receiving too many requests from your account, or you reached a limit of your plan. "
                + "Wait a minute, then try again."
        case .noNetwork:
            "\(vendor) could not be reached. Check your internet connection, then try again. Parakeet, which you can "
                + "download under Speech to Text in Settings, also works offline."
        case .timedOut: "\(vendor) took too long to answer. Try again in a moment."
        case .recordingTooLarge: "The recording is too long for \(vendor). Make shorter recordings."
        case .noSpeech: "No speech was heard. Check your microphone, then try again."
        case .requestRejected:
            "\(vendor) could not process this recording. Check your personal dictionary, languages and account, then try again."
        case .serverProblem(let status): "\(vendor) is having a problem (error \(status)). Try again in a few minutes."
        case .unexpectedResponse: "\(vendor) sent an answer that SpillQuill does not understand. Try again in a moment."
        case .unreadableRecording: "The recording could not be prepared. It may be damaged, or your disk may be full."
        case .invalidEndpoint:
            "That is not an Azure address. Copy the endpoint from your Azure resource, or type its region, such as "
                + "westeurope."
        case .modelProblem:
            "\(vendor) could not start on this Mac. Try again. If it keeps failing, remove it in Settings and "
                + "download it again."
        }
    }
}
