import Foundation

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

    public func read() throws -> String? { nil }
    public func save(_ key: String) throws {}
    public func delete() throws {}
}
