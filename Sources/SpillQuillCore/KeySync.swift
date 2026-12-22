import Foundation
import Observation

/// Where iCloud keeps which engines have a key on one of the user's devices. Never the keys themselves.
@MainActor
public protocol KeyEngineStoring: AnyObject {
    /// Engine names, each with its endpoint, which only Microsoft has.
    func readKeyEngines() -> [String: String]
    func writeKeyEngines(_ engines: [String: String])
}

/// Whether API keys sync through iCloud Keychain, which encrypts them end to end. Only while the settings sync too:
/// its switch is under theirs. Also tells iCloud which engines have a key, so a new device can say which keys are on
/// their way, and Microsoft's endpoint, which the key needs.
@MainActor
@Observable
public final class KeySync {
    nonisolated static let isOnKey = "syncsKeys"

    public private(set) var isOn: Bool

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let stores: [Vendor: KeychainAPIKeyStore]
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let engines: (any KeyEngineStoring)?
    @ObservationIgnored private let settingsSyncIsOn: @MainActor () -> Bool

    public init(
        stores: [Vendor: KeychainAPIKeyStore], settings: AppSettings, engines: (any KeyEngineStoring)?,
        defaults: UserDefaults = .standard, settingsSyncIsOn: @escaping @MainActor () -> Bool
    ) {
        self.stores = stores
        self.settings = settings
        self.engines = engines
        self.defaults = defaults
        self.settingsSyncIsOn = settingsSyncIsOn
        isOn = defaults.object(forKey: Self.isOnKey) as? Bool ?? true
    }

    /// For the key stores, which ask it at each use: the keyboard has no `KeySync`. `suiteName` nil is the standard
    /// defaults. On unless the user turned keys or the whole sync off.
    public nonisolated static func syncs(suiteName: String?) -> @Sendable () -> Bool {
        {
            let defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
            return (defaults.object(forKey: isOnKey) as? Bool ?? true)
                && (defaults.object(forKey: SettingsSync.isOnKey) as? Bool ?? true)
        }
    }

    /// False in builds that cannot sync keys, such as a Mac app without a team ID.
    public var isAvailable: Bool { engines != nil && stores.values.contains(where: \.canSync) }

    /// Keys and settings both sync.
    public var isSyncing: Bool { isAvailable && isOn && settingsSyncIsOn() }

    /// At launch: keys go where the setting says, and iCloud hears which engines this device has keys for.
    public func start() {
        settle(keepingKeys: true)
        publish()
    }

    public func turnOn() {
        isOn = true
        defaults.set(true, forKey: Self.isOnKey)
        start()
    }

    /// The synced keys stay in iCloud Keychain for the other devices. With `keepingKeys`, this device keeps its
    /// own copy; without, as when a new device starts fresh, it takes none.
    public func turnOff(keepingKeys: Bool = true) {
        isOn = false
        defaults.set(false, forKey: Self.isOnKey)
        settle(keepingKeys: keepingKeys)
    }

    /// The whole sync was turned on or off.
    public func settingsSyncChanged() { start() }

    /// A key was saved on this device.
    public func saved(_ vendor: Vendor) { publish() }

    /// A key was removed on this device, and with syncing on, everywhere.
    public func removed(_ vendor: Vendor) {
        guard isSyncing, let engines else { return }
        var list = engines.readKeyEngines()
        guard list.removeValue(forKey: vendor.rawValue) != nil else { return }
        engines.writeKeyEngines(list)
    }

    /// The engines that another device has a key for, by what iCloud says.
    public func enginesInCloud() -> [Vendor] {
        guard isAvailable, let engines else { return [] }
        return Vendor.online.filter { engines.readKeyEngines()[$0.rawValue] != nil }
    }

    /// The engines whose key iCloud Keychain already brought.
    public func arrived() -> [Vendor] {
        Vendor.online.filter { stores[$0]?.hasSyncedKey() == true }
    }

    /// Takes Microsoft's endpoint from iCloud when this device has none: its key is useless without it.
    public func adoptEndpoint() {
        guard settings.microsoftEndpoint.isEmpty, let endpoint = engines?.readKeyEngines()[Vendor.microsoft.rawValue],
              !endpoint.isEmpty else { return }
        settings.setMicrosoftEndpoint(endpoint)
    }

    private func settle(keepingKeys: Bool) {
        for store in stores.values { try? store.settle(keepsSynced: keepingKeys) }
    }

    /// Adds this device's engines to the list. Nothing is taken out here: a device whose keys have not arrived yet
    /// would otherwise empty it.
    private func publish() {
        guard isSyncing, let engines else { return }
        var list = engines.readKeyEngines()
        for (vendor, store) in stores where (try? store.hasKey()) == true {
            let endpoint = vendor == .microsoft ? settings.microsoftEndpoint : ""
            if list[vendor.rawValue] == nil || (!endpoint.isEmpty && list[vendor.rawValue] != endpoint) {
                list[vendor.rawValue] = endpoint
            }
        }
        if list != engines.readKeyEngines() { engines.writeKeyEngines(list) }
    }
}
