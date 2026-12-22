import AVFAudio
import SwiftUI

@main
struct SpillQuillApp: App {
    @Environment(\.scenePhase) private var phase
    private let model = AppModel()

    var body: some Scene {
        WindowGroup {
            HomeView(model: model)
                .tint(Ink.honey)
                .preferredColorScheme(.dark)
                .onChange(of: phase) { _, phase in if phase == .active { model.refresh() } }
        }
    }
}

enum Route: Hashable {
    case transcript(Transcript.ID)
    case settings, service, languages, dictionary, replacements, privacy, sync, keyboard, about, statistics
}

@MainActor
@Observable
final class AppModel {
    private(set) var services: Services
    /// Parakeet, for dictation in the app only.
    let parakeet: Parakeet
    private(set) var dictation: Dictation
    private(set) var sync: SettingsSync
    private(set) var cloud: ICloudStore
    /// Whether keys sync through iCloud Keychain.
    private(set) var keySync: KeySync
    var path: [Route] = []
    var isRecording = false
    /// The transcript that the next dictation is added to, when Add more started it.
    var addingTo: Transcript?
    /// The part that was just added, lit up for a moment.
    var justAdded: (id: Transcript.ID, index: Int)?
    var isSettingUp: Bool
    /// True on the iPad's wide layout, where a new text is selected in the list instead of opened on its own page.
    var isWide = false
    /// The text selected in the iPad's list.
    var selected: Transcript.ID?
    @ObservationIgnored private let recorder = NativeRecorder()

    init() {
        let parakeet = Parakeet(defaults: UserDefaults(suiteName: Services.group) ?? .standard)
        self.parakeet = parakeet
        let services = Services(local: parakeet.transcriber, usesLocal: { [parakeet] in parakeet.isUsed })
        self.services = services
        dictation = Dictation(services: services, recorder: recorder)
        let cloud = ICloudStore(defaults: services.defaults)
        self.cloud = cloud
        let sync = SettingsSync(settings: services.settings, cloud: cloud, defaults: services.defaults)
        self.sync = sync
        keySync = Self.keySync(services: services, cloud: cloud, sync: sync)
        isSettingUp = !services.defaults.bool(forKey: "setUp")
        connect()
        watch = WatchLink { [unowned self] in self.services }
        watch?.start()
    }

    /// Hands the Apple Watch the engine, key and settings, and takes in the texts it dictated.
    @ObservationIgnored private var watch: WatchLink?

    /// Picks up the texts that the keyboard added while the app was in the background.
    func refresh() {
        guard !dictation.isBusy, !isRecording else { return }
        services = Services(local: parakeet.transcriber, usesLocal: { [parakeet] in parakeet.isUsed })
        dictation = Dictation(services: services, recorder: recorder)
        cloud = ICloudStore(defaults: services.defaults)
        sync = SettingsSync(settings: services.settings, cloud: cloud, defaults: services.defaults)
        keySync = Self.keySync(services: services, cloud: cloud, sync: sync)
        connect()
        // A key removed in the Watch's absence, for example.
        watch?.send()
    }

    func finishSetup() {
        services.defaults.set(true, forKey: "setUp")
        isSettingUp = false
        sync.start()
        keySync.start()
    }

    func record(addingTo transcript: Transcript? = nil) {
        addingTo = transcript
        Task {
            // Without a service, the recording screen says what to do, so the microphone can wait.
            if services.engine != nil, AVAudioApplication.shared.recordPermission == .undetermined {
                _ = await AVAudioApplication.requestRecordPermission()
            }
            isRecording = true
            dictation.start()
        }
    }

    func transcript(_ id: Transcript.ID) -> Transcript? { services.history.transcripts.first { $0.id == id } }

    /// Removes one dictation from a text, or the whole transcript with its last one.
    func delete(part index: Int, of id: Transcript.ID) {
        guard let old = transcript(id), old.pieces.indices.contains(index) else { return }
        var pieces = old.pieces
        pieces.remove(at: index)
        if pieces.isEmpty {
            path.removeAll { $0 == .transcript(id) }
            try? services.history.remove(id)
        } else {
            try? services.history.replace(Transcript(id: id, parts: pieces, createdAt: old.createdAt, vendor: old.vendor, device: old.device))
        }
    }

    /// Asks the iPad's window to open Settings at these pages.
    var settingsRequest: [Route]?

    /// Leaves the recording screen for the Speech to Text settings, where the key is pasted.
    func openEngineSettings() {
        dictation.dismissProblem()
        isRecording = false
        if isWide {
            // The sheet can open only once the recording screen has gone.
            Task {
                try? await Task.sleep(for: .seconds(0.6))
                settingsRequest = [.service]
            }
        } else {
            path = [.settings, .service]
        }
    }

    /// Removes a whole text.
    func delete(_ id: Transcript.ID) {
        if selected == id { selected = nil }
        path.removeAll { $0 == .transcript(id) }
        try? services.history.remove(id)
    }

    private static func keySync(services: Services, cloud: ICloudStore, sync: SettingsSync) -> KeySync {
        KeySync(
            stores: services.keyStores, settings: services.settings, engines: cloud, defaults: services.defaults,
            settingsSyncIsOn: { [weak sync] in sync?.isOn ?? false }
        )
    }

    private func connect() {
        if isSettingUp {
            // A new device first offers what is in iCloud, so nothing is merged before the user chooses.
            sync.hold()
            sync.fetch()
        } else {
            sync.start()
            keySync.start()
        }
        services.onKeyChange = { [weak self] vendor, saved in
            if saved { self?.keySync.saved(vendor) } else { self?.keySync.removed(vendor) }
        }
        dictation.onText = { [weak self] transcript in
            guard let self else { return }
            isRecording = false
            // Kept from the start: a full history may have dropped it to make room for the new text.
            if let kept = addingTo {
                let old = self.transcript(kept.id) ?? kept, id = old.id
                addingTo = nil
                let pieces = old.pieces + [transcript.text]
                try? services.history.remove(transcript.id)
                try? services.history.replace(Transcript(id: id, parts: pieces, createdAt: old.createdAt, vendor: transcript.vendor ?? old.vendor, device: old.device))
                justAdded = (id, pieces.count - 1)
                return
            }
            addingTo = nil
            if isWide {
                selected = transcript.id
            } else {
                path = [.transcript(transcript.id)]
            }
        }
    }
}

/// iCloud's storage for settings, shared with the Mac app. Builds without Apple's permission to use iCloud simply
/// never receive anything.
@MainActor
@Observable
final class ICloudStore: CloudStoring, KeyEngineStoring {
    private static let key = "settings"
    private static let enginesKey = "keyEngines"
    private static let lastSyncKey = "lastCloudSync"

    /// When this device last handed settings to iCloud, got some from it, or checked it. iOS does not say when it
    /// really reaches Apple's servers, so this is the closest it can tell.
    private(set) var lastSync: Date?

    @ObservationIgnored var onEvent: (@MainActor (CloudEvent) -> Void)?
    @ObservationIgnored private let store = NSUbiquitousKeyValueStore.default
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored nonisolated(unsafe) private var observer: (any NSObjectProtocol)?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        lastSync = defaults.object(forKey: Self.lastSyncKey) as? Date
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
        ) { [weak self] notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            let full = reason == NSUbiquitousKeyValueStoreQuotaViolationChange
            MainActor.assumeIsolated {
                if !full { self?.synced() }
                self?.onEvent?(full ? .full : .changed)
            }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func read() -> Data? { store.data(forKey: Self.key) }

    func write(_ data: Data) {
        store.set(data, forKey: Self.key)
        synced()
    }

    func refresh() {
        if store.synchronize() { synced() }
    }

    func readKeyEngines() -> [String: String] { store.dictionary(forKey: Self.enginesKey) as? [String: String] ?? [:] }

    func writeKeyEngines(_ engines: [String: String]) {
        store.set(engines, forKey: Self.enginesKey)
        synced()
    }

    /// False when this device is not signed in to iCloud, so nothing can sync.
    var isAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    private func synced() {
        guard isAvailable else { return }
        lastSync = .now
        defaults.set(lastSync, forKey: Self.lastSyncKey)
    }
}
