import Foundation
import Security

public protocol APIKeyStoring: Sendable {
    /// Returns nil when no key is stored.
    func read() throws -> String?
    /// Trims whitespace. Replaces any existing key.
    func save(_ key: String) throws
    /// Succeeds when there is nothing to delete.
    func delete() throws
    /// Whether a key is stored, without reading it.
    func hasKey() throws -> Bool
}

extension APIKeyStoring {
    public func hasKey() throws -> Bool { try read()?.isEmpty == false }
}

/// Stores the key in the Keychain, and nowhere else. With key sync on, that is iCloud Keychain, which encrypts it end
/// to end and brings it to the user's other devices.
public struct KeychainAPIKeyStore: APIKeyStoring {
    public enum Keychain: Sendable, Equatable {
        /// The Mac's older keychain, for builds without a team ID, such as local ones. Keys stay on this Mac.
        case file
        /// The keychain of iOS, and of Mac builds with a team ID. It can sync. `group` nil is the app's first.
        case dataProtection(group: String?)
    }

    public let service: String
    private let account: String
    private let keychain: Keychain
    private let wantsSync: @Sendable () -> Bool

    /// `syncs` is asked at each use, so the keyboard follows a change made in the app.
    public init(
        service: String, vendor: Vendor = .openAI, keychain: Keychain = .file,
        syncs: @escaping @Sendable () -> Bool = { false }
    ) {
        self.service = service
        account = "\(vendor.rawValue)-api-key"
        self.keychain = keychain
        wantsSync = syncs
    }

    /// Whether this keychain can sync at all. On iOS every keychain can.
    public var canSync: Bool {
        #if os(macOS)
        keychain != .file
        #else
        true
        #endif
    }

    private var syncs: Bool { canSync && wantsSync() }

    // The data protection keychain needs a team ID, which an ad-hoc signed Mac app does not have, so there the older
    // one is used. `synced` nil is the older keychain, which knows nothing of syncing.
    private func query(synced: Bool?) -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
        guard let synced else { return query }
        query[kSecAttrSynchronizable] = synced
        if case .dataProtection(let group) = keychain {
            #if os(macOS)
            query[kSecUseDataProtectionKeychain] = true
            #endif
            if let group { query[kSecAttrAccessGroup] = group }
        }
        return query
    }

    /// Where keys are read and written now: synced, local, or on a Mac without a team ID the older keychain.
    private var places: [Bool?] {
        guard canSync else { return [nil] }
        return syncs ? [true, false] : [false]
    }

    public func read() throws -> String? {
        for synced in places {
            if let key = try read(synced: synced) { return key }
        }
        // A Mac that gained a team ID still has the key in the older keychain. It is copied, not moved, so a local
        // build of the app keeps it too.
        if keychain != .file, canSync, let key = try? read(synced: nil) {
            try write(key, synced: syncs)
            return key
        }
        return nil
    }

    private func read(synced: Bool?) throws -> String? {
        var query = query(synced: synced)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else {
            throw KeychainError(status: errSecDecode)
        }
        return key
    }

    /// Does not ask for the key itself, so macOS has no reason to ask the user for permission.
    public func hasKey() throws -> Bool {
        for synced in places {
            let status = SecItemCopyMatching(query(synced: synced) as CFDictionary, nil)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            if status == errSecSuccess { return true }
        }
        if keychain != .file, canSync { return try read() != nil }
        return false
    }

    public func save(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw TranscriptionError.missingAPIKey }
        guard canSync else { return try write(key, synced: nil) }
        try write(key, synced: syncs)
        // Only one copy is used: the synced one while syncing.
        if syncs { try remove(synced: false) }
    }

    private func write(_ key: String, synced: Bool?) throws {
        let value = Data(key.utf8)
        let query = query(synced: synced)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData: value] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData] = value
            // A synced item cannot be tied to this device. Both stay readable for the keyboard after the first unlock.
            item[kSecAttrAccessible] = synced == true
                ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    /// Removes the key here and, while syncing, on the user's other devices too.
    public func delete() throws {
        for synced in places { try remove(synced: synced) }
        if keychain != .file, canSync { try remove(synced: nil) }
    }

    private func remove(synced: Bool?) throws {
        let status = SecItemDelete(query(synced: synced) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    /// Puts the key where the sync setting says, after it changed. Turned on, this device's key goes to iCloud
    /// Keychain. Turned off, the synced key is copied to this device if `keepsSynced`, and left in iCloud Keychain
    /// for the other devices.
    public func settle(keepsSynced: Bool = true) throws {
        guard canSync else { return }
        if syncs {
            if let local = try read(synced: false) {
                try write(local, synced: true)
                try remove(synced: false)
            }
        } else if keepsSynced, try read(synced: false) == nil, let synced = try read(synced: true) {
            try write(synced, synced: false)
        }
    }

    /// Whether iCloud Keychain brought a key, whatever the sync setting.
    public func hasSyncedKey() -> Bool {
        canSync && SecItemCopyMatching(query(synced: true) as CFDictionary, nil) == errSecSuccess
    }
}


struct KeychainError: LocalizedError, Equatable {
    let status: OSStatus

    var errorDescription: String? {
        let reason = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error \(status)."
        return "The Keychain, where your API key is stored, could not be used. \(reason)"
    }
}
