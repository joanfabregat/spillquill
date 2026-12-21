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

    init() {
        let defaults = UserDefaults(suiteName: Self.group) ?? .standard
        let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.group)
            ?? URL.applicationSupportDirectory
        let settings = AppSettings(defaults: defaults)
        let keyStores = Dictionary(uniqueKeysWithValues: Vendor.online.map {
            ($0, KeychainAPIKeyStore(service: Self.identifier, vendor: $0))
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
        processor = DictationProcessor(
            transcriber: ChosenVendorTranscriber(choice: vendors, transcribers: transcribers),
            settings: settings, history: history, recordings: recordings, usage: usage, vendor: { vendors.current }
        )
        recordings.discardExpired()
    }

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
    }

    func deleteKey(for vendor: Vendor) throws {
        try keyStores[vendor]?.delete()
        vendors.remove(vendor)
    }

    private static func ready(keyStores: [Vendor: KeychainAPIKeyStore], settings: AppSettings) -> Set<Vendor> {
        var ready = Set(keyStores.filter { (try? $0.value.hasKey()) == true }.keys)
        if settings.microsoftEndpoint.isEmpty { ready.remove(.microsoft) }
        return ready
    }
}
