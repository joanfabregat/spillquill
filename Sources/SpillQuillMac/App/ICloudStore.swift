import Foundation
import Security
import SpillQuillCore

/// iCloud's storage for settings. The user sees no file, and macOS does the sending and receiving.
@MainActor
final class ICloudStore: CloudStoring {
    private static let key = "settings"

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

    func read() -> Data? { store.data(forKey: Self.key) }
    func write(_ data: Data) { store.set(data, forKey: Self.key) }
    func refresh() { store.synchronize() }
}
