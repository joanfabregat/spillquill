import AppKit
import Carbon.HIToolbox

enum ShortcutError: LocalizedError, Equatable {
    case needsModifier
    case reserved
    case unavailable
    case needsAccessibility

    var errorDescription: String? {
        switch self {
        case .needsModifier: "Use at least one of Command, Control or Option, or a function key."
        case .reserved: "That shortcut is used for editing text in every app. Choose another one."
        case .unavailable: "That shortcut is not available. Another app may be using it. Choose another one."
        case .needsAccessibility: "The Globe key needs the Accessibility permission. Allow it, and it starts working."
        }
    }
}

struct Shortcut: Codable, Equatable, Sendable {
    struct Modifiers: OptionSet, Codable, Sendable {
        let rawValue: Int

        static let command = Modifiers(rawValue: cmdKey)
        static let shift = Modifiers(rawValue: shiftKey)
        static let option = Modifiers(rawValue: optionKey)
        static let control = Modifiers(rawValue: controlKey)
    }

    var keyCode: UInt16
    var modifiers: Modifiers

    static let standard = Shortcut(keyCode: UInt16(kVK_ANSI_D), modifiers: [.control, .option])
    /// The key with a globe on it, also marked fn.
    static let globe = Shortcut(keyCode: UInt16(kVK_Function), modifiers: [])
    static let escape = Shortcut(keyCode: UInt16(kVK_Escape), modifiers: [])
}

extension Shortcut {
    init(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        var modifiers: Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        self.init(keyCode: keyCode, modifiers: modifiers)
    }

    /// `character` is what the key types in the current layout.
    func validate(character: String?) throws {
        if self == .globe { return }
        let isFunctionKey = Self.functionKeys.contains(Int(keyCode))
        guard isFunctionKey || !modifiers.isDisjoint(with: [.command, .option, .control]) else {
            throw ShortcutError.needsModifier
        }
        // Command-V in particular would make the app trigger itself when it pastes.
        if modifiers == .command, let character, "acvxz".contains(character.lowercased()) {
            throw ShortcutError.reserved
        }
    }

    var modifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        return flags
    }

    @MainActor
    var displayText: String {
        displayText(character: KeyboardLayout.character(for: keyCode))
    }

    /// For the middle of a sentence, such as "Hold … and speak".
    @MainActor
    var textInSentence: String { self == .globe ? "the Globe key" : displayText }

    func displayText(character: String?) -> String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + (specialKeyName ?? character?.uppercased() ?? "Key \(keyCode)")
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private var specialKeyName: String? {
        if let index = Self.functionKeys.firstIndex(of: Int(keyCode)) {
            return "F\(index + 1)"
        }
        return switch Int(keyCode) {
        case kVK_Function: "Globe"
        case kVK_Space: "Space"
        case kVK_Return: "↩"
        case kVK_ANSI_KeypadEnter: "⌤"
        case kVK_Tab: "⇥"
        case kVK_Delete: "⌫"
        case kVK_ForwardDelete: "⌦"
        case kVK_Escape: "⎋"
        case kVK_LeftArrow: "←"
        case kVK_RightArrow: "→"
        case kVK_UpArrow: "↑"
        case kVK_DownArrow: "↓"
        case kVK_Home: "↖"
        case kVK_End: "↘"
        case kVK_PageUp: "⇞"
        case kVK_PageDown: "⇟"
        default: nil
        }
    }
}
