import AppKit
import ApplicationServices

@MainActor
protocol PasteKeyboard {
    var isAllowed: Bool { get }
    /// Returns once the user has let go of the modifier keys, or after a short time.
    func waitForModifierRelease() async
    /// Presses Command-V. Returns false if that was not possible.
    func sendPaste() -> Bool
}

struct SystemKeyboard: PasteKeyboard {
    var isAllowed: Bool { AXIsProcessTrusted() }

    /// Adds the app to the Accessibility list and shows the system's question.
    static func requestPermission() {
        // The constant is a global variable, which Swift 6 does not accept, so this spells out its value.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func waitForModifierRelease() async {
        let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
        for _ in 0..<50 {
            if CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: modifiers) { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    func sendPaste() -> Bool {
        // A private source with explicit flags ignores any key that the user is still holding.
        let source = CGEventSource(stateID: .privateState)
        // By default, posting an event briefly blocks real typing.
        source?.localEventsSuppressionInterval = 0
        let key = KeyboardLayout.pasteKeyCode()
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}
