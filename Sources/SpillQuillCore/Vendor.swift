import Foundation
import Observation

/// Who turns speech into text.
public enum Vendor: String, CaseIterable, Codable, Identifiable, Sendable {
    case openAI = "openai"
    case microsoft
    case google
    /// Runs on this device. Needs a download instead of a key.
    case parakeet

    public var id: Self { self }

    /// The ones that receive recordings over the internet, with the user's own key.
    public static let online: [Vendor] = [.openAI, .microsoft, .google]

    /// The company, or the model when there is no company involved.
    public var name: String {
        switch self {
        case .openAI: "OpenAI"
        case .microsoft: "Microsoft"
        case .google: "Google"
        case .parakeet: "Parakeet"
        }
    }

    public var modelName: String {
        switch self {
        case .openAI: "GPT Transcribe"
        case .microsoft: "MAI-Transcribe"
        case .google: "Gemini"
        case .parakeet: "On this Mac"
        }
    }
}

extension Vendor {
    /// The public price in US dollars, checked in December 2026. Google bills by token, so its price is Google's own
    /// estimate per minute.
    public var dollarsPerMinute: Double {
        switch self {
        case .openAI: 0.0045
        case .microsoft: 0.10 / 60
        case .google: 0.0032
        case .parakeet: 0
        }
    }
}

extension Vendor {
    /// The share of words that came out right in SpillQuill's own test of December 2026, described in
    /// docs/ACCURACY.md. Nil until a vendor has been tested.
    public var measuredAccuracy: Double? {
        switch self {
        case .microsoft: 0.992
        case .google: 0.973
        case .openAI: 0.959
        case .parakeet: 0.944
        }
    }

    /// For example "99.2% accurate in our test".
    /// Short, for a row: "99.2% accurate".
    public var accuracyLabel: String {
        guard let measuredAccuracy else { return "Not tested yet" }
        return "\(measuredAccuracy.formatted(.percent.precision(.fractionLength(1)))) accurate"
    }

    public var accuracyText: String {
        guard let measuredAccuracy else { return "Not tested yet" }
        return "\(measuredAccuracy.formatted(.percent.precision(.fractionLength(1)))) accurate in our test"
    }

    /// The most accurate first, and the untested ones last.
    public static func byAccuracy(_ vendors: [Vendor]) -> [Vendor] {
        vendors.sorted { ($0.measuredAccuracy ?? -1) > ($1.measuredAccuracy ?? -1) }
    }
}

/// Which vendors are set up, and which one is used.
@MainActor
@Observable
public final class VendorChoice {
    static let defaultsKey = "vendor"

    public private(set) var ready: Set<Vendor>
    private var selected: Vendor?
    @ObservationIgnored private let defaults: UserDefaults

    /// The first vendor that is ready is used until the user chooses.
    public init(ready: Set<Vendor>, defaults: UserDefaults = .standard) {
        self.ready = ready
        self.defaults = defaults
        selected = defaults.string(forKey: Self.defaultsKey).flatMap(Vendor.init)
        if selected == nil { select(inOrder.first) }
    }

    /// Nil while the chosen vendor is not set up. Another one never takes over by itself: that could send a
    /// recording to a company that the user did not choose.
    public var current: Vendor? { selected.flatMap { ready.contains($0) ? $0 : nil } }

    /// The vendors to choose from.
    public var inOrder: [Vendor] { Vendor.allCases.filter(ready.contains) }

    public func select(_ vendor: Vendor?) {
        selected = vendor
        defaults.set(vendor?.rawValue, forKey: Self.defaultsKey)
    }

    /// The user finished setting this one up.
    public func add(_ vendor: Vendor) {
        ready.insert(vendor)
        if current == nil { select(vendor) }
    }

    /// The user removed this one, after being told which vendor is used next.
    public func remove(_ vendor: Vendor) {
        let next = next(without: vendor)
        ready.remove(vendor)
        if selected == vendor { select(next) }
    }

    /// Which vendor is used once this one is removed.
    public func next(without vendor: Vendor) -> Vendor? {
        selected == vendor ? inOrder.first { $0 != vendor } : current
    }
}

/// Parakeet standing in for the chosen online vendor while there is no connection, one dictation at a time.
/// The choice itself never changes.
@MainActor
@Observable
public final class ParakeetFallback {
    /// Whether the Mac has a usable connection. Assumed until told otherwise.
    public var isOnline = true { didSet { if isOnline != oldValue { onChange?() } } }
    @ObservationIgnored public var onChange: (@MainActor () -> Void)?
    @ObservationIgnored private let choice: VendorChoice

    public init(choice: VendorChoice) {
        self.choice = choice
    }

    /// The online vendor that Parakeet can stand in for. Nil when Parakeet is not ready or already chosen.
    public var replaceable: Vendor? {
        guard let current = choice.current, current != .parakeet, choice.ready.contains(.parakeet) else { return nil }
        return current
    }

    /// Parakeet transcribes the next dictation without trying the chosen vendor first.
    public var isActive: Bool { !isOnline && replaceable != nil }

    /// Errors that mean the vendor could not be reached, as opposed to a refusal such as a bad key or a quota.
    public nonisolated static func isConnectivityProblem(_ reason: TranscriptionError) -> Bool {
        reason == .noNetwork || reason == .timedOut
    }
}

/// Hands each recording to the vendor that is chosen at that moment, or to Parakeet when that vendor cannot be
/// reached and a fallback is given.
@MainActor
public final class ChosenVendorTranscriber: Transcribing {
    private let choice: VendorChoice
    private let transcribers: [Vendor: any Transcribing]
    private let fallback: ParakeetFallback?
    private let temporaryDirectory: URL

    public init(
        choice: VendorChoice, transcribers: [Vendor: any Transcribing], fallback: ParakeetFallback? = nil,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) {
        self.choice = choice
        self.transcribers = transcribers
        self.fallback = fallback
        self.temporaryDirectory = temporaryDirectory
    }

    public func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        try await transcription(fileAt: url, options: options).text
    }

    public func transcription(fileAt url: URL, options: TranscriptionOptions) async throws -> Transcription {
        guard let vendor = choice.current, transcribers[vendor] != nil else { throw TranscriptionError.missingAPIKey }
        if fallback?.isActive == true, transcribers[.parakeet] != nil {
            return Transcription(text: try await transcribe(url, with: .parakeet, options: options), vendor: .parakeet)
        }
        do {
            return Transcription(text: try await transcribe(url, with: vendor, options: options), vendor: vendor)
        } catch let error as VendorError where ParakeetFallback.isConnectivityProblem(error.reason) {
            // The same recording again, on this Mac. Parakeet may have been removed in the meantime.
            guard fallback?.replaceable == vendor, transcribers[.parakeet] != nil else { throw error }
            return Transcription(text: try await transcribe(url, with: .parakeet, options: options), vendor: .parakeet)
        }
    }

    private func transcribe(_ url: URL, with vendor: Vendor, options: TranscriptionOptions) async throws -> String {
        guard let transcriber = transcribers[vendor] else { throw TranscriptionError.missingAPIKey }
        do {
            guard RecordingFormat(of: url) != vendor.recordingFormat else {
                return try await transcriber.transcribe(fileAt: url, options: options)
            }
            // Made for another vendor.
            let converted = temporaryDirectory
                .appending(path: "spillquill-audio-\(UUID().uuidString).\(vendor.recordingFormat.rawValue)")
            defer { try? FileManager.default.removeItem(at: converted) }
            try await Task.detached { try RecordingFile.convert(url, to: converted) }.value
            return try await transcriber.transcribe(fileAt: converted, options: options)
        } catch let reason as TranscriptionError {
            throw VendorError(vendor: vendor, reason: reason)
        }
    }
}

/// A transcription error that says whose it is.
public struct VendorError: LocalizedError, Equatable, Sendable {
    public let vendor: Vendor
    public let reason: TranscriptionError

    public init(vendor: Vendor, reason: TranscriptionError) {
        self.vendor = vendor
        self.reason = reason
    }

    public var errorDescription: String? { reason.message(from: vendor.name) }
}
