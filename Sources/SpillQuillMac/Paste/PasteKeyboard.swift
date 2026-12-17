#if FullEdition
import AppKit
import ApplicationServices

@MainActor
protocol PasteKeyboard {
    var isAllowed: Bool { get }
    /// Returns once the user has let go of the modifier keys, or after a short time.
    func waitForModifierRelease() async
    /// Presses Command-V. Returns false if that was not possible.
    func sendPaste() -> Bool
    /// Types the text, whatever the keyboard layout. Returns false, with nothing typed, if that was not possible.
    func type(_ text: TypeableText) async -> Bool
}

/// Text that can be typed without pressing Return or Tab, which could send a message or leave the field.
struct TypeableText: Equatable {
    /// macOS drops whatever goes over this many UTF-16 units in one key press.
    static let maximumLength = 20

    /// What to type with each key press. Characters are never split.
    let pieces: [String]

    init?(_ text: String) {
        guard !text.unicodeScalars.contains(where: {
            $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0)
        }) else { return nil }
        var pieces: [String] = []
        var piece = ""
        for character in text {
            let length = character.utf16.count
            guard length <= Self.maximumLength else { return nil }
            if piece.utf16.count + length > Self.maximumLength {
                pieces.append(piece)
                piece = ""
            }
            piece.append(character)
        }
        if !piece.isEmpty { pieces.append(piece) }
        self.pieces = pieces
    }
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
        guard let press = Self.keyPress(KeyboardLayout.pasteKeyCode(), flags: .maskCommand) else { return false }
        for event in press { event.post(tap: .cghidEventTap) }
        return true
    }

    func type(_ text: TypeableText) async -> Bool {
        // All events are made first, so that a failure cannot leave half of the text typed.
        var presses: [[CGEvent]] = []
        for piece in text.pieces {
            guard let press = Self.keyPress(typing: piece) else { return false }
            presses.append(press)
        }
        for press in presses {
            for event in press { event.post(tap: .cghidEventTap) }
            // Some browser-based apps lose text that arrives all at once.
            try? await Task.sleep(for: .milliseconds(8))
        }
        return true
    }

    static func keyPress(typing text: String) -> [CGEvent]? {
        // The text replaces whatever the key itself would type.
        guard let press = keyPress(0, flags: []) else { return nil }
        let units = Array(text.utf16)
        for event in press { event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
        return press
    }

    private static func keyPress(_ key: CGKeyCode, flags: CGEventFlags) -> [CGEvent]? {
        // A private source with explicit flags ignores any key that the user is still holding.
        let source = CGEventSource(stateID: .privateState)
        // By default, posting an event briefly blocks real typing.
        source?.localEventsSuppressionInterval = 0
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return nil }
        down.flags = flags
        up.flags = flags
        return [down, up]
    }
}
#endif
