import Foundation
import Observation

/// The shortcut that starts and stops dictation: remembers it, registers it and changes it safely.
@MainActor
@Observable
final class GlobalShortcut {
    nonisolated static let defaultsKey = "globalShortcut"

    private(set) var current: Shortcut
    private(set) var errorMessage: String?

    /// Chosen by the user, but waiting for the Accessibility permission.
    private(set) var waiting: Shortcut?

    /// What the user wants, even if it does not work yet.
    var chosen: Shortcut { waiting ?? current }

    @ObservationIgnored var handlers = HotKeyHandlers(press: {})
    @ObservationIgnored private var id: UInt32?
    private let defaults: UserDefaults
    private let hotKeys: any HotKeyRegistering

    init(defaults: UserDefaults, hotKeys: any HotKeyRegistering) {
        self.defaults = defaults
        self.hotKeys = hotKeys
        let saved = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        // The other edition may have saved the Globe key, which needs Accessibility.
        let isUsable = saved != .globe || Edition.usesAccessibility
        current = isUsable ? saved ?? .standard : .standard
    }

    /// Also called when a permission may have changed.
    func activate() {
        if let waiting { return change(to: waiting) }
        guard id == nil else { return }
        do {
            id = try register(current)
            errorMessage = nil
        } catch {
            if error as? ShortcutError == .needsAccessibility { waiting = current }
            errorMessage = error.localizedDescription
        }
    }

    /// Takes the Globe key, unless the user has chosen something before.
    func suggestGlobe() {
        guard Edition.usesAccessibility, waiting == nil, defaults.data(forKey: Self.defaultsKey) == nil else { return }
        change(to: .globe)
    }

    /// Lets the settings field see the current shortcut instead of starting a dictation.
    func suspend() {
        if let id { hotKeys.unregister(id) }
        id = nil
    }

    /// Keeps the old shortcut working if the new one is refused.
    func change(to new: Shortcut) {
        waiting = nil
        guard new != current || id == nil else {
            // Saved even so, because now the user has chosen it.
            save()
            return errorMessage = nil
        }
        do {
            try new.validate(character: KeyboardLayout.character(for: new.keyCode))
            let newID = try register(new)
            suspend()
            id = newID
            current = new
            save()
            errorMessage = nil
        } catch {
            activate()
            if error as? ShortcutError == .needsAccessibility { waiting = new }
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(current), forKey: Self.defaultsKey)
    }

    private func register(_ shortcut: Shortcut) throws -> UInt32 {
        try hotKeys.register(shortcut, handlers: HotKeyHandlers(
            press: { [weak self] in self?.handlers.press() },
            release: { [weak self] in self?.handlers.release() },
            interrupt: { [weak self] in self?.handlers.interrupt() }
        ))
    }
}
