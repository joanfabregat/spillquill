import Foundation
import Observation
import SpillQuillCore

@MainActor
@Observable
final class APIKeyModel: Identifiable {
    enum Status: Equatable {
        case idle, testing, saved, removed
        case failed(String)
    }

    enum RegionChoice: Hashable {
        case none, custom
        case region(MicrosoftRegion.ID)
    }

    let vendor: Vendor
    var draft = ""
    /// Only used by Microsoft, whose customers each have their own address.
    var region: RegionChoice
    /// Only used with `RegionChoice.custom`.
    var customEndpoint = ""
    var asksToRemove = false
    /// Removing the key also removes it on the user's other devices, through iCloud Keychain.
    var removesEverywhere: Bool { syncsKeys() }
    /// Whether to show what the service receives, and ask for permission to send it.
    var asksToSend = false
    private(set) var hasSavedKey = false
    /// The Keychain could not be used, so nobody knows whether there is a key.
    private(set) var isUnreadable = false
    private(set) var status = Status.idle

    private let store: any APIKeyStoring
    private let test: @Sendable (_ key: String, _ endpoint: String) async throws -> Void
    private let onSave: @MainActor (_ endpoint: String) -> Void
    private let onRemove: @MainActor () -> Void
    private let syncsKeys: @MainActor () -> Bool

    init(
        vendor: Vendor = .openAI, store: any APIKeyStoring, endpoint: String = "",
        test: @escaping @Sendable (_ key: String, _ endpoint: String) async throws -> Void,
        onSave: @escaping @MainActor (_ endpoint: String) -> Void = { _ in },
        onRemove: @escaping @MainActor () -> Void = {},
        syncsKeys: @escaping @MainActor () -> Bool = { false }
    ) {
        self.vendor = vendor
        if endpoint.isEmpty {
            region = .none
        } else if MicrosoftRegion.all.contains(where: { $0.id == endpoint }) {
            region = .region(endpoint)
        } else {
            region = .custom
            customEndpoint = endpoint
        }
        self.store = store
        self.test = test
        self.onSave = onSave
        self.onRemove = onRemove
        self.syncsKeys = syncsKeys
        do {
            hasSavedKey = try store.hasKey()
        } catch {
            isUnreadable = true
            status = .failed(error.localizedDescription)
        }
    }

    nonisolated var id: Vendor { vendor }
    var needsEndpoint: Bool { vendor == .microsoft }

    var canSave: Bool {
        !trimmedDraft.isEmpty && status != .testing && (!needsEndpoint || !trimmedEndpoint.isEmpty)
    }

    /// Dictations only go to services with a saved key. So the first key of each one needs the user's permission.
    func submit() async {
        guard canSave else { return }
        if hasSavedKey { await testAndSave() } else { asksToSend = true }
    }

    /// After the user agreed.
    func testAndSave() async {
        guard canSave else { return }
        let key = trimmedDraft
        let endpoint = trimmedEndpoint
        status = .testing
        do {
            try await test(key, endpoint)
            try store.save(key)
            draft = ""
            hasSavedKey = true
            isUnreadable = false
            status = .saved
            onSave(endpoint)
        } catch let reason as TranscriptionError {
            status = .failed(VendorError(vendor: vendor, reason: reason).localizedDescription)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func remove() {
        do {
            try store.delete()
            hasSavedKey = false
            status = .removed
            onRemove()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private var trimmedEndpoint: String {
        switch region {
        case .none: ""
        case .region(let id): id
        case .custom: customEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
}
