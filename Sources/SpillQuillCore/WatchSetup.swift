import Foundation

/// What the iPhone app hands its Apple Watch, so that the Watch can dictate on its own: the app's online engine,
/// that engine's key, and the settings that shape a transcription. WatchConnectivity encrypts it between the paired
/// devices. Never written to a log or to disk outside the Watch's Keychain and settings.
public struct WatchSetup: Codable, Equatable, Sendable {
    /// Nil until an online engine is set up on the iPhone. Never Parakeet, which the Watch cannot run.
    public var engine: Vendor?
    /// The engine's key. Nil when it has none, which removes the Watch's copy.
    public var key: String?
    public var microsoftEndpoint: String
    public var languages: [String]
    public var vocabulary: [String]
    public var replacements: [Replacement]
    public var leavesOutFillers: Bool

    public init(
        engine: Vendor?, key: String?, microsoftEndpoint: String, languages: [String], vocabulary: [String],
        replacements: [Replacement], leavesOutFillers: Bool
    ) {
        self.engine = engine == .parakeet ? nil : engine
        self.key = key
        self.microsoftEndpoint = microsoftEndpoint
        self.languages = languages
        self.vocabulary = vocabulary
        self.replacements = replacements
        self.leavesOutFillers = leavesOutFillers
    }

    /// Whether the Watch can dictate with it.
    public var isReady: Bool {
        guard let engine, key?.isEmpty == false else { return false }
        return engine != .microsoft || !microsoftEndpoint.isEmpty
    }
}

/// The names in the messages between the iPhone app and the Watch app.
public enum WatchMessage {
    /// The iPhone's `WatchSetup`, as JSON, in its application context.
    public static let setup = "setup"
    /// The Watch text's id, as a string, so that the Watch knows which ones arrived.
    public static let id = "id"
    /// A finished Watch text, as a JSON `Transcript`, sent to the iPhone for its history.
    public static let transcript = "transcript"
    /// How long the Watch recording was, in seconds, for the iPhone's statistics.
    public static let seconds = "seconds"
}
