import Foundation

/// What the app and the keyboard share: settings, keys, the chosen service and the saved texts. Everything lives in
/// the app group, which the keyboard can only write to with Full Access.
@MainActor
final class Services {
    /// Also the Mac app's Keychain service, so that keys can be shared through iCloud later.
    static let identifier = "com.joanfabregat.spillquill"
    static let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String ?? ""
    /// The same setting as the Mac app's “Transcripts to keep”. The iPhone keeps 25 until you choose.
    static let historyLimitKey = "historyLimit"
    static func historyLimit(in defaults: UserDefaults) -> Int {
        let saved = defaults.integer(forKey: historyLimitKey)
        return HistoryStore.limits.contains(saved) ? saved : 25
    }

    let defaults: UserDefaults
    let settings: AppSettings
    let keyStores: [Vendor: KeychainAPIKeyStore]
    let vendors: VendorChoice
    let history: HistoryStore
    let recordings: RecordingStore
    let processor: DictationProcessor
    /// Words and time for each day and service, as on the Mac. Never what was said.
    let usage: UsageStore
    /// The online engine the app uses when it differs from the keyboard's. The keyboard ignores it.
    let appOnline: AppOnlineChoice
    /// True while the app dictates with Parakeet. Always false in the keyboard, which has no model.
    let usesLocal: @MainActor @Sendable () -> Bool
    /// Told when a key was saved (true) or removed here, so that iCloud hears which engines have one.
    var onKeyChange: (@MainActor (Vendor, Bool) -> Void)?

    /// `local` is Parakeet, which only the app passes.
    init(local: (any Transcribing)? = nil, usesLocal usesLocalWhenAsked: @escaping @MainActor @Sendable () -> Bool = { false }) {
        let defaults = UserDefaults(suiteName: Self.group) ?? .standard
        let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.group)
            ?? URL.applicationSupportDirectory
        let settings = AppSettings(defaults: defaults)
        let keyStores = Dictionary(uniqueKeysWithValues: Vendor.online.map {
            ($0, KeychainAPIKeyStore(
                service: Self.identifier, vendor: $0, keychain: .dataProtection(group: nil),
                syncs: KeySync.syncs(suiteName: Self.group)
            ))
        })
        let vendors = VendorChoice(ready: Self.ready(keyStores: keyStores, settings: settings), defaults: defaults)
        let history = HistoryStore(
            directory: directory.appending(path: "History", directoryHint: .isDirectory), limit: Self.historyLimit(in: defaults)
        )
        let recordings = RecordingStore(directory: directory.appending(path: "Recordings", directoryHint: .isDirectory))
        let usage = UsageStore(directory: directory.appending(path: "Statistics", directoryHint: .isDirectory))
        let transcribers: [Vendor: any Transcribing] = [
            .openAI: OpenAITranscriber(keyStore: keyStores[.openAI]!),
            .microsoft: MicrosoftTranscriber(keyStore: keyStores[.microsoft]!, endpoint: { await settings.microsoftEndpoint }),
            .google: GeminiTranscriber(keyStore: keyStores[.google]!),
        ]
        self.defaults = defaults
        self.settings = settings
        self.keyStores = keyStores
        self.vendors = vendors
        self.history = history
        self.recordings = recordings
        self.usage = usage
        let appOnline = AppOnlineChoice(defaults: defaults, vendors: vendors)
        self.appOnline = appOnline
        let online = ChosenVendorTranscriber(choice: vendors, transcribers: transcribers)
        // The keyboard has no model, whatever it is asked.
        let usesLocal: @MainActor @Sendable () -> Bool
        if local == nil { usesLocal = { false } } else { usesLocal = usesLocalWhenAsked }
        self.usesLocal = usesLocal
        let transcriber: any Transcribing
        let vendor: @MainActor () -> Vendor?
        if let local {
            var all = transcribers
            all[.parakeet] = local
            // One fixed choice per engine, kept out of the app group, where the keyboard reads its own.
            let each = Dictionary(uniqueKeysWithValues: all.map { engine, transcriber in
                let choice = VendorChoice(ready: [engine], defaults: UserDefaults(suiteName: "engine-\(engine.rawValue)") ?? .standard)
                choice.select(engine)
                return (engine, ChosenVendorTranscriber(choice: choice, transcribers: [engine: transcriber]) as any Transcribing)
            })
            vendor = { usesLocal() ? .parakeet : appOnline.current }
            transcriber = InAppTranscriber(engines: each, vendor: vendor)
        } else {
            vendor = { vendors.current }
            transcriber = online
        }
        processor = DictationProcessor(
            transcriber: transcriber, settings: settings, history: history, recordings: recordings, usage: usage,
            vendor: vendor
        )
        self.isApp = local != nil
        recordings.discardExpired()
    }

    let isApp: Bool

    /// The engine the next dictation uses here: in the app, Parakeet or the app's online engine; in the keyboard,
    /// the keyboard's.
    var engine: Vendor? { isApp ? (usesLocal() ? .parakeet : appOnline.current) : vendors.current }

    func hasKey(_ vendor: Vendor) -> Bool { (try? keyStores[vendor]?.hasKey()) == true }

    /// Checks the key with the service before saving it.
    func save(key: String, for vendor: Vendor, endpoint: String = "") async throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        switch vendor {
        case .openAI: try await OpenAITranscriber.test(key: key)
        case .microsoft: try await MicrosoftTranscriber.test(key: key, endpoint: endpoint)
        case .google: try await GeminiTranscriber.test(key: key)
        case .parakeet: return
        }
        try keyStores[vendor]?.save(key)
        if vendor == .microsoft { settings.setMicrosoftEndpoint(endpoint) }
        vendors.add(vendor)
        vendors.select(vendor)
        onKeyChange?(vendor, true)
    }

    /// Picks up keys that iCloud Keychain brought since launch, or that are no longer used once key sync is off.
    func reloadKeys() {
        let ready = Self.ready(keyStores: keyStores, settings: settings)
        for vendor in ready where !vendors.ready.contains(vendor) { vendors.add(vendor) }
        for vendor in vendors.ready where !ready.contains(vendor) { vendors.remove(vendor) }
    }

    func deleteKey(for vendor: Vendor) throws {
        try keyStores[vendor]?.delete()
        vendors.remove(vendor)
        onKeyChange?(vendor, false)
    }

    private static func ready(keyStores: [Vendor: KeychainAPIKeyStore], settings: AppSettings) -> Set<Vendor> {
        var ready = Set(keyStores.filter { (try? $0.value.hasKey()) == true }.keys)
        if settings.microsoftEndpoint.isEmpty { ready.remove(.microsoft) }
        return ready
    }
}

/// The app's dictations go to the engine chosen for the app, which can differ from the keyboard's.
@MainActor
private final class InAppTranscriber: Transcribing {
    let engines: [Vendor: any Transcribing]
    let vendor: @MainActor () -> Vendor?

    init(engines: [Vendor: any Transcribing], vendor: @escaping @MainActor () -> Vendor?) {
        self.engines = engines
        self.vendor = vendor
    }

    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        try await transcription(fileAt: url, options: options).text
    }

    func transcription(fileAt url: URL, options: TranscriptionOptions) async throws -> Transcription {
        guard let vendor = vendor(), let engine = engines[vendor] else { throw TranscriptionError.missingAPIKey }
        return try await engine.transcription(fileAt: url, options: options)
    }
}

/// The online engine the app uses, when it is not Parakeet. Until one is chosen, or once its key is removed, the app
/// uses the keyboard's.
@MainActor
@Observable
final class AppOnlineChoice {
    static let key = "appEngine"
    private let defaults: UserDefaults
    private let vendors: VendorChoice
    private var saved: Vendor?

    init(defaults: UserDefaults, vendors: VendorChoice) {
        self.defaults = defaults
        self.vendors = vendors
        saved = defaults.string(forKey: Self.key).flatMap(Vendor.init(rawValue:))
    }

    var current: Vendor? {
        if let saved, vendors.ready.contains(saved) { return saved }
        return vendors.current
    }

    func select(_ vendor: Vendor) {
        saved = vendor
        defaults.set(vendor.rawValue, forKey: Self.key)
    }
}
