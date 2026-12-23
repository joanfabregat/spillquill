import Foundation
import Observation

/// A small storage that the system keeps the same on all devices of the user.
@MainActor
public protocol CloudStoring: AnyObject {
    var onEvent: (@MainActor (CloudEvent) -> Void)? { get set }
    /// False when this device is not signed in to iCloud, so nothing can sync.
    var isAvailable: Bool { get }
    func read() -> Data?
    func write(_ data: Data)
    /// Asks for news. They arrive as an event.
    func refresh()
}

public enum CloudEvent: Sendable {
    /// Another device changed something, or the first download finished.
    case changed
    case full
}

/// Keeps the vocabulary, the replacements and the languages the same on all devices. API keys, the shortcut and
/// everything else about one device stay there.
@MainActor
@Observable
public final class SettingsSync {
    public enum Problem {
        case full
        /// Another device has a newer app, which stores something that this one would damage.
        case needsUpdate
    }

    nonisolated static let isOnKey = "syncsSettings"
    private static let stateKey = "syncState"
    private static let lastSyncedKey = "lastSettingsSync"

    public private(set) var isOn: Bool
    public private(set) var problem: Problem?
    /// When this device last put its settings together with what iCloud has here. The system does not say when it
    /// really reaches Apple's servers, so this is the closest it can tell.
    public private(set) var lastSynced: Date?
    /// For a moment after `syncNow`, so that the user sees that it did something.
    public private(set) var isSyncing = false

    private let settings: AppSettings
    private let cloud: any CloudStoring
    private let defaults: UserDefaults
    private let now: () -> Date
    private let feedback: Duration
    private var state: SyncState?
    private var isApplying = false
    /// True while a new device has not chosen yet whether to take what is in iCloud.
    private var isHeld = false

    public init(
        settings: AppSettings, cloud: any CloudStoring, defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init, feedback: Duration = .seconds(1)
    ) {
        self.settings = settings
        self.cloud = cloud
        self.defaults = defaults
        self.now = now
        self.feedback = feedback
        // On unless the user turned it off.
        isOn = defaults.object(forKey: Self.isOnKey) as? Bool ?? true
        state = defaults.data(forKey: Self.stateKey).flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) }
        lastSynced = defaults.object(forKey: Self.lastSyncedKey) as? Date
        settings.onChange = { [weak self] in self?.settingsChanged() }
        cloud.onEvent = { [weak self] in self?.received($0) }
    }

    /// False when this device is not signed in to iCloud.
    public var isAvailable: Bool { cloud.isAvailable }

    public func start() {
        isHeld = false
        guard isOn else { return }
        cloud.refresh()
        record()
        exchange()
    }

    /// Asks macOS to send and fetch the settings soon, and merges what it already has. macOS decides when it really
    /// talks to iCloud; what arrives later is merged when it does.
    public func syncNow() {
        guard isOn, !isSyncing else { return }
        isSyncing = true
        start()
        Task {
            try? await Task.sleep(for: feedback)
            isSyncing = false
        }
    }

    /// What is on this device and what is in iCloud are put together. Nothing is lost on either side.
    public func turnOn() {
        guard !isOn else { return }
        isOn = true
        defaults.set(true, forKey: Self.isOnKey)
        start()
    }

    /// Everything stays as it is, here and in iCloud.
    public func turnOff() {
        isOn = false
        problem = nil
        state = nil
        defaults.set(false, forKey: Self.isOnKey)
        defaults.removeObject(forKey: Self.stateKey)
    }

    /// What iCloud holds, for a new device to offer.
    public struct Summary: Equatable, Sendable {
        public let words: Int
        public let replacements: Int
        public let languages: [String]
    }

    /// Nil when iCloud has nothing yet, or settings from a newer app that this one cannot read.
    public func cloudSummary() -> Summary? {
        guard let data = cloud.read(), let state = try? JSONDecoder().decode(SyncState.self, from: data) else { return nil }
        let summary = Summary(
            words: state.vocabulary.items.count, replacements: state.replacements.items.count,
            languages: state.languages.items
        )
        return summary.words + summary.replacements + summary.languages.count == 0 ? nil : summary
    }

    /// Nothing is merged until `start`, so that a new device can first offer what is in iCloud.
    public func hold() { isHeld = true }

    /// Asks for what iCloud has without merging it, as the first setup does before the user chooses.
    public func fetch() { cloud.refresh() }

    private func settingsChanged() {
        guard isOn, !isHeld, !isApplying else { return }
        record()
        exchange()
    }

    private func received(_ event: CloudEvent) {
        guard isOn, !isHeld else { return }
        switch event {
        case .changed: exchange()
        case .full: problem = .full
        }
    }

    /// Notes what the user changed on this device.
    private func record() {
        let date = now()
        let isFirstTime = state == nil
        var state = state ?? SyncState()
        state.languages.record(settings.languages.map { ($0, $0) }, now: date) {
            (try? Validation.language($0)) == $0
        }
        state.vocabulary.record(settings.vocabulary.map { ($0, $0) }, now: date) { (try? Validation.term($0)) == $0 }
        state.replacements.record(settings.replacements.map { ($0.id.uuidString, $0) }, now: date) { _ in true }
        if state.leavesOutFillers.value != settings.leavesOutFillers {
            // The first time, nobody knows when it was chosen, so a choice made on another device counts for more.
            let changed = isFirstTime ? .longAgo : max(date, state.leavesOutFillers.changed + 0.001)
            state.leavesOutFillers = SyncedValue(value: settings.leavesOutFillers, changed: changed)
        }
        save(state)
    }

    /// Merges what is in iCloud into this device, and writes the result back if iCloud lacks something.
    private func exchange() {
        guard var merged = state else { return }
        var stored: SyncState?
        if let data = cloud.read() {
            struct Version: Decodable { let version: Int }
            let version = (try? JSONDecoder().decode(Version.self, from: data))?.version ?? 0
            guard version <= SyncState.currentVersion else {
                problem = .needsUpdate
                return
            }
            // Damaged data is replaced with what is on this device.
            stored = try? JSONDecoder().decode(SyncState.self, from: data)
        }
        if problem == .needsUpdate { problem = nil }
        if let stored { merged.merge(stored, now: now()) }

        // First the settings and then the notes about them. After a crash in between, `record` sees the difference.
        isApplying = true
        settings.apply(
            languages: merged.languages.items, vocabulary: merged.vocabulary.items,
            replacements: merged.replacements.items, leavesOutFillers: merged.leavesOutFillers.value
        )
        isApplying = false
        save(merged)
        if merged != stored, let data = try? JSONEncoder().encode(merged) {
            problem = nil
            cloud.write(data)
        }
        guard cloud.isAvailable else { return }
        lastSynced = now()
        defaults.set(lastSynced, forKey: Self.lastSyncedKey)
    }

    private func save(_ newState: SyncState) {
        guard newState != state else { return }
        state = newState
        defaults.set(try? JSONEncoder().encode(newState), forKey: Self.stateKey)
    }
}
