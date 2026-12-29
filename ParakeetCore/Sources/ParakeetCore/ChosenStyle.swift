import Foundation

/// The style to write in, loaded when it is first needed. A style that is missing or broken never costs a dictation:
/// the model then writes in its own style, and `failed` says so.
actor ChosenStyle<Parts: Sendable> {
    private let load: @Sendable (URL) async throws -> Parts
    /// Nil for the model's own style.
    private(set) var folder: URL?
    /// Whether the last attempt to use this style failed. Each recording tries again.
    private(set) var failed = false { didSet { if failed != oldValue { onChange?() } } }
    private var onChange: (@Sendable () -> Void)?
    private var parts: Parts?

    init(load: @escaping @Sendable (URL) async throws -> Parts) { self.load = load }

    /// Called each time `failed` changes, and now if it is true already.
    func watch(_ onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        if failed { onChange() }
    }

    func use(_ folder: URL?) {
        guard folder != self.folder else { return }
        (self.folder, parts, failed) = (folder, nil, false)
    }

    func prepare() async { _ = await loaded() }

    func unload() { parts = nil }

    /// Has `write` write in this style, or in the model's own when that does not work.
    func text(_ write: @Sendable (Parts?) async throws -> String) async throws -> String {
        let folder = folder
        guard let parts = await loaded() else { return try await write(nil) }
        do {
            return try await write(parts)
        } catch {
            try Task.checkCancellation()
            let text = try await write(nil)
            // Only now is it clear that the style was the problem, and not the recording.
            if self.folder == folder { (self.parts, failed) = (nil, true) }
            return text
        }
    }

    private func loaded() async -> Parts? {
        guard let folder else { return nil }
        if let parts { return parts }
        let loaded = try? await load(folder)
        // Another style may have been chosen meanwhile.
        if self.folder == folder { (parts, failed) = (loaded, loaded == nil && !Task.isCancelled) }
        return loaded
    }
}
