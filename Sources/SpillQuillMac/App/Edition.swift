import AppKit

// SpillQuill comes in two editions. The full one uses the Accessibility permission to type the text and to find the
// cursor, and updates itself. The Mac App Store does not accept that, so its edition leaves the code out. Build that
// one with `swift build --disable-default-traits`. What differs is here. The files that only the full edition needs
// are skipped whole.

#if !FullEdition

/// The Mac App Store edition: the text goes to the clipboard, and nothing needs Accessibility.
enum Edition {
    static var usesAccessibility: Bool { false }
    static var isAccessibilityAllowed: Bool { false }

    /// Completes "Hold the key, speak, and let go: …".
    static let result = "the text is on the clipboard, and Command-V pastes it."
    static let permissions = "macOS will ask for the microphone, to record you."

    @MainActor static func requestAccessibility() {}

    @MainActor static func makeOutput() -> any TextOutput { ClipboardOutput(pasteboard: .general) }

    @MainActor static func watchGlobeKey(_ handlers: HotKeyHandlers) throws -> @MainActor () -> Void {
        throw ShortcutError.unavailable
    }

    /// The App Store installs the updates.
    @MainActor static func makeUpdates(gate: RelaunchGate) -> Updates? { nil }

    /// Always unknown, which puts the bubble at the bottom of the screen.
    static func locateCursor(frontApp: pid_t?) -> CGRect? { nil }
}

#else

/// The full edition, downloaded from GitHub.
enum Edition {
    static var usesAccessibility: Bool { true }
    static var isAccessibilityAllowed: Bool { AXIsProcessTrusted() }

    /// Completes "Hold the key, speak, and let go: …".
    static let result = "the text appears at your cursor."
    static let permissions = "macOS will ask for the microphone, to record you, and for Accessibility, to paste."

    /// The request is what adds the app to the list. The system's own question may not appear a second time, so this
    /// opens the list as well.
    @MainActor static func requestAccessibility() {
        SystemKeyboard.requestPermission()
        SystemSettings.openAccessibility()
    }

    @MainActor static func makeOutput() -> any TextOutput {
        Paster(pasteboard: .general, keyboard: SystemKeyboard())
    }

    /// Returns what stops it again.
    @MainActor static func watchGlobeKey(_ handlers: HotKeyHandlers) throws -> @MainActor () -> Void {
        guard isAccessibilityAllowed else { throw ShortcutError.needsAccessibility }
        let key = GlobeKey(handlers: handlers)
        guard key.start() else { throw ShortcutError.unavailable }
        return { key.stop() }
    }

    @MainActor static func makeUpdates(gate: RelaunchGate) -> Updates? { SparkleUpdater.makeUpdates(gate: gate) }

    static func locateCursor(frontApp: pid_t?) -> CGRect? { TextCursor.locate(frontApp: frontApp) }
}

#endif
