import AppKit
import Carbon.HIToolbox
import Testing
@testable import SpillQuillMac

@MainActor
struct ShortcutTests {
    private let storage = TemporaryDefaults()
    private let hotKeys = FakeHotKeys()
    private let other = Shortcut(keyCode: UInt16(kVK_F6), modifiers: [])

    @Test func showsModifiersInTheUsualOrder() {
        #expect(Shortcut.standard.displayText(character: "d") == "⌃⌥D")
        let all = Shortcut(keyCode: UInt16(kVK_Space), modifiers: [.command, .shift, .option, .control])
        #expect(all.displayText(character: nil) == "⌃⌥⇧⌘Space")
        #expect(other.displayText(character: nil) == "F6")
        #expect(Shortcut.globe.displayText(character: nil) == "Globe")
        #expect(Shortcut.globe.textInSentence == "the Globe key")
        #expect(Shortcut(keyCode: 200, modifiers: .command).displayText(character: nil) == "⌘Key 200")
    }

    @Test func readsModifiersFromAnEvent() {
        let shortcut = Shortcut(keyCode: 2, flags: [.control, .option, .capsLock, .function])
        #expect(shortcut == .standard)
        #expect(shortcut.modifierFlags == [.control, .option])
    }

    @Test func requiresAModifierOrAFunctionKey() throws {
        #expect(throws: ShortcutError.needsModifier) {
            try Shortcut(keyCode: 2, modifiers: []).validate(character: "d")
        }
        #expect(throws: ShortcutError.needsModifier) {
            try Shortcut(keyCode: 2, modifiers: .shift).validate(character: "d")
        }
        try Shortcut.standard.validate(character: "d")
        try other.validate(character: nil)
        try Shortcut.globe.validate(character: nil)
    }

    @Test func refusesEditingShortcuts() throws {
        #expect(throws: ShortcutError.reserved) {
            try Shortcut(keyCode: 9, modifiers: .command).validate(character: "v")
        }
        try Shortcut(keyCode: 9, modifiers: [.command, .shift]).validate(character: "v")
    }

    @Test func remembersTheShortcut() {
        let shortcut = GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys)
        #expect(shortcut.current == .standard)
        shortcut.activate()
        shortcut.change(to: other)
        #expect(Array(hotKeys.registered.values) == [other])
        #expect(GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys).current == other)
    }

    @Test(arguments: [false, true]) func keepsTheOldShortcutWhenTheNewOneIsRefused(suspended: Bool) {
        let shortcut = GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys)
        var presses = 0
        shortcut.handlers = HotKeyHandlers(press: { presses += 1 })
        shortcut.activate()
        hotKeys.refused = [other]
        if suspended { shortcut.suspend() }
        shortcut.change(to: other)
        #expect(shortcut.current == .standard)
        #expect(shortcut.errorMessage == ShortcutError.unavailable.errorDescription)
        hotKeys.press(.standard)
        #expect(presses == 1)
        #expect(GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys).current == .standard)
    }

    @Test func reportsAFailureAtLaunch() {
        hotKeys.refused = [.standard]
        let shortcut = GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys)
        shortcut.activate()
        #expect(shortcut.errorMessage != nil)
        shortcut.change(to: other)
        #expect(shortcut.errorMessage == nil)
        #expect(Array(hotKeys.registered.values) == [other])
    }

    #if FullEdition
    @Test func globeKeyStartsWorkingOnceAccessibilityIsAllowed() {
        hotKeys.isAccessibilityAllowed = false
        let shortcut = GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys)
        shortcut.activate()
        shortcut.change(to: .globe)
        #expect(shortcut.current == .standard)
        #expect(shortcut.waiting == .globe)
        #expect(Array(hotKeys.registered.values) == [.standard])
        hotKeys.isAccessibilityAllowed = true
        shortcut.activate()
        #expect(shortcut.current == .globe)
        #expect(shortcut.waiting == nil)
        #expect(shortcut.errorMessage == nil)
        #expect(Array(hotKeys.registered.values) == [.globe])
    }

    @Test func savedGlobeKeyRecoversFromAMissingPermission() {
        GlobalShortcut(defaults: storage.defaults, hotKeys: FakeHotKeys()).change(to: .globe)
        hotKeys.isAccessibilityAllowed = false
        let shortcut = GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys)
        shortcut.activate()
        #expect(shortcut.waiting == .globe)
        hotKeys.isAccessibilityAllowed = true
        shortcut.activate()
        #expect(Array(hotKeys.registered.values) == [.globe])
    }
    #endif

    @Test func escapeIsOnlyTakenWhileArmed() {
        let escape = EscapeKey(hotKeys: hotKeys)
        var presses = 0
        escape.arm { presses += 1 }
        hotKeys.press(.escape)
        escape.disarm()
        hotKeys.press(.escape)
        #expect(presses == 1)
        #expect(hotKeys.registered.isEmpty)
    }

    @Test func findsThePasteKey() {
        let key = KeyboardLayout.pasteKeyCode()
        let character = KeyboardLayout.character(for: key, carbonModifiers: cmdKey)
        #expect(character == "v" || key == UInt16(kVK_ANSI_V))
    }
}
