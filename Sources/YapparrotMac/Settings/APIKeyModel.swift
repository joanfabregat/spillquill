import Foundation
import Observation
import YapparrotCore

@MainActor
@Observable
final class APIKeyModel {
    enum Status: Equatable {
        case idle, testing, saved, removed
        case failed(String)
    }

    var draft = ""
    var asksToRemove = false
    private(set) var hasSavedKey = false
    private(set) var status = Status.idle

    private let store: any APIKeyStoring
    private let test: @Sendable (String) async throws -> Void
    private let onSave: @MainActor () -> Void

    init(
        store: any APIKeyStoring, test: @escaping @Sendable (String) async throws -> Void,
        onSave: @escaping @MainActor () -> Void = {}
    ) {
        self.store = store
        self.test = test
        self.onSave = onSave
        do {
            hasSavedKey = try store.read()?.isEmpty == false
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    var canSave: Bool { !trimmedDraft.isEmpty && status != .testing }

    func testAndSave() async {
        guard canSave else { return }
        let key = trimmedDraft
        status = .testing
        do {
            try await test(key)
            try store.save(key)
            draft = ""
            hasSavedKey = true
            status = .saved
            onSave()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func remove() {
        do {
            try store.delete()
            hasSavedKey = false
            status = .removed
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
}
