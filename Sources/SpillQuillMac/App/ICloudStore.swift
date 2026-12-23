import Foundation
import Security
import SpillQuillCore

/// iCloud's storage for settings. The user sees no file, and macOS does the sending and receiving.
@MainActor
final class ICloudStore: CloudStoring, KeyEngineStoring {
    private static let key = "settings"
    private static let enginesKey = "keyEngines"

    var onEvent: (@MainActor (CloudEvent) -> Void)?
    private let store = NSUbiquitousKeyValueStore.default
    private var observer: (any NSObjectProtocol)?

    /// Nil in builds without Apple's permission to use iCloud, such as local ones.
    init?() {
        let name = "com.apple.developer.ubiquity-kvstore-identifier" as CFString
        guard let task = SecTaskCreateFromSelf(nil), SecTaskCopyValueForEntitlement(task, name, nil) != nil else {
            return nil
        }
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
        ) { [weak self] notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            let event = reason == NSUbiquitousKeyValueStoreQuotaViolationChange ? CloudEvent.full : .changed
            MainActor.assumeIsolated { self?.onEvent?(event) }
        }
    }

    var isAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }
    func read() -> Data? { store.data(forKey: Self.key) }
    func write(_ data: Data) { store.set(data, forKey: Self.key) }
    func refresh() { store.synchronize() }

    func readKeyEngines() -> [String: String] { store.dictionary(forKey: Self.enginesKey) as? [String: String] ?? [:] }
    func writeKeyEngines(_ engines: [String: String]) { store.set(engines, forKey: Self.enginesKey) }
}

extension KeychainAPIKeyStore.Keychain {
    /// The keychain that this build may use. With a team ID, the release adds a keychain group to the signature and
    /// keys can sync with the iPhone and iPad. Without, as in local builds, they stay in the older keychain.
    static var fromSignature: Self {
        let name = "keychain-access-groups" as CFString
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(task, name, nil) as? [String], let group = groups.first
        else { return .file }
        return .dataProtection(group: group)
    }
}
