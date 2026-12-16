import Foundation
import Security

public protocol APIKeyStoring: Sendable {
    /// Returns nil when no key is stored.
    func read() throws -> String?
    /// Trims whitespace. Replaces any existing key.
    func save(_ key: String) throws
    /// Succeeds when there is nothing to delete.
    func delete() throws
}

/// Stores the key in the Keychain, and nowhere else.
public struct KeychainAPIKeyStore: APIKeyStoring {
    public let service: String

    public init(service: String) {
        self.service = service
    }

    // The data protection keychain needs a team ID, which an ad-hoc signed Mac app does not have, so it is not
    // requested here. Items are not synchronizable unless asked for.
    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "openai-api-key"]
    }

    public func read() throws -> String? {
        var query = query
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

    public func save(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw TranscriptionError.missingAPIKey }
        let value = Data(key.utf8)

        var status = SecItemUpdate(query as CFDictionary, [kSecValueData: value] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData] = value
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

struct KeychainError: LocalizedError, Equatable {
    let status: OSStatus

    var errorDescription: String? {
        let reason = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error \(status)."
        return "The Keychain, where your API key is stored, could not be used. \(reason)"
    }
}
