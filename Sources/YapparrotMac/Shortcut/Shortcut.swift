import AppKit
import Carbon.HIToolbox

enum ShortcutError: LocalizedError, Equatable {
    case needsModifier
    case reserved
    case unavailable

    var errorDescription: String? {
        switch self {
        case .needsModifier: "Use at least one of Command, Control or Option, or a function key."
        case .reserved: "That shortcut is used for editing text in every app. Choose another one."
        case .unavailable: "That shortcut is not available. Another app may be using it. Choose another one."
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

    func displayText(character: String?) -> String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + (specialKey?.name ?? character?.uppercased() ?? "Key \(keyCode)")
    }

    /// For showing the shortcut next to a menu item.
    @MainActor
    var menuKeyEquivalent: String {
        guard let specialKey else { return KeyboardLayout.character(for: keyCode)?.lowercased() ?? "" }
        return UnicodeScalar(specialKey.character).map { String(Character($0)) } ?? ""
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private var specialKey: (name: String, character: Int)? {
        if let index = Self.functionKeys.firstIndex(of: Int(keyCode)) {
            return ("F\(index + 1)", NSF1FunctionKey + index)
        }
        return switch Int(keyCode) {
        case kVK_Space: ("Space", 0x20)
        case kVK_Return: ("↩", 0x0D)
        case kVK_ANSI_KeypadEnter: ("⌤", 0x03)
        case kVK_Tab: ("⇥", 0x09)
        case kVK_Delete: ("⌫", 0x08)
        case kVK_ForwardDelete: ("⌦", 0x7F)
        case kVK_Escape: ("⎋", 0x1B)
        case kVK_LeftArrow: ("←", NSLeftArrowFunctionKey)
        case kVK_RightArrow: ("→", NSRightArrowFunctionKey)
        case kVK_UpArrow: ("↑", NSUpArrowFunctionKey)
        case kVK_DownArrow: ("↓", NSDownArrowFunctionKey)
        case kVK_Home: ("↖", NSHomeFunctionKey)
        case kVK_End: ("↘", NSEndFunctionKey)
        case kVK_PageUp: ("⇞", NSPageUpFunctionKey)
        case kVK_PageDown: ("⇟", NSPageDownFunctionKey)
        default: nil
        }
    }
}
