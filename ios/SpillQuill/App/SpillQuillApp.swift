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
    private(set) var dictation: Dictation
    private(set) var sync: SettingsSync
    private(set) var cloud: ICloudStore
    var path: [Route] = []
    var isRecording = false
    /// The transcript that the next dictation is added to, when Add more started it.
    var addingTo: Transcript?
    /// The part that was just added, lit up for a moment.
    var justAdded: (id: Transcript.ID, index: Int)?
    var isSettingUp: Bool
    @ObservationIgnored private let recorder = NativeRecorder()

    init() {
        let services = Services()
        self.services = services
        dictation = Dictation(services: services, recorder: recorder)
        let cloud = ICloudStore(defaults: services.defaults)
        self.cloud = cloud
        sync = SettingsSync(settings: services.settings, cloud: cloud, defaults: services.defaults)
        isSettingUp = !services.defaults.bool(forKey: "setUp")
        connect()
    }

    /// Picks up the texts that the keyboard added while the app was in the background.
    func refresh() {
        guard !dictation.isBusy, !isRecording else { return }
        services = Services()
        dictation = Dictation(services: services, recorder: recorder)
        cloud = ICloudStore(defaults: services.defaults)
        sync = SettingsSync(settings: services.settings, cloud: cloud, defaults: services.defaults)
        connect()
    }

    func finishSetup() {
        services.defaults.set(true, forKey: "setUp")
        isSettingUp = false
    }

    func record(addingTo transcript: Transcript? = nil) {
        addingTo = transcript
        Task {
            // Without a service, the recording screen says what to do, so the microphone can wait.
            if services.vendors.current != nil, AVAudioApplication.shared.recordPermission == .undetermined {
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
            try? services.history.replace(Transcript(id: id, parts: pieces, createdAt: old.createdAt, vendor: old.vendor))
        }
    }

    private func connect() {
        sync.start()
        dictation.onText = { [weak self] transcript in
            guard let self else { return }
            isRecording = false
            // Kept from the start: a full history may have dropped it to make room for the new text.
            if let kept = addingTo {
                let old = self.transcript(kept.id) ?? kept, id = old.id
                addingTo = nil
                let pieces = old.pieces + [transcript.text]
                try? services.history.remove(transcript.id)
                try? services.history.replace(Transcript(id: id, parts: pieces, createdAt: old.createdAt, vendor: transcript.vendor ?? old.vendor))
                justAdded = (id, pieces.count - 1)
                return
            }
            addingTo = nil
            path = [.transcript(transcript.id)]
        }
    }
}

/// iCloud's storage for settings, shared with the Mac app. Builds without Apple's permission to use iCloud simply
/// never receive anything.
@MainActor
@Observable
final class ICloudStore: CloudStoring {
    private static let key = "settings"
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

    /// False when this device is not signed in to iCloud, so nothing can sync.
    var isAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    private func synced() {
        guard isAvailable else { return }
        lastSync = .now
        defaults.set(lastSync, forKey: Self.lastSyncKey)
    }
}
