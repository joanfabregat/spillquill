import AppKit
import Testing
@testable import SpillQuillMac

@MainActor
struct EditionTests {
    /// Uses a private pasteboard, never the real clipboard.
    @Test func clipboardOutputLeavesTheTextToPaste() async {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("Old", forType: .string)
        let output = ClipboardOutput(pasteboard: pasteboard)
        #expect(await output.paste("One\ntwo") == .copied)
        #expect(pasteboard.string(forType: .string) == "One\ntwo")
        output.restoreNow()
        #expect(pasteboard.string(forType: .string) == "One\ntwo")
    }

    #if !FullEdition
    @Test func storeEditionOnlyCopies() {
        #expect(!Edition.usesAccessibility)
        #expect(Edition.makeOutput() is ClipboardOutput)
        #expect(Edition.locateCursor(frontApp: ProcessInfo.processInfo.processIdentifier) == nil)
    }

    @Test func storeEditionDoesNotPromiseToType() {
        for text in [Edition.result, Edition.permissions] {
            #expect(!text.contains("Accessibility") && !text.contains("cursor"))
        }
    }

    @Test func storeEditionRefusesTheGlobeKey() {
        #expect(throws: ShortcutError.unavailable) { try SystemHotKeys().register(.globe, handlers: .init(press: {})) }
    }

    @Test func storeEditionReplacesAGlobeKeySavedByTheOtherOne() throws {
        let storage = TemporaryDefaults()
        storage.defaults.set(try JSONEncoder().encode(Shortcut.globe), forKey: GlobalShortcut.defaultsKey)
        let hotKeys = FakeHotKeys()
        let shortcut = GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys)
        shortcut.activate()
        #expect(shortcut.current == .standard)
        #expect(Array(hotKeys.registered.values) == [.standard])
    }
    #else
    @Test func fullEditionTypes() {
        #expect(Edition.usesAccessibility)
        #expect(Edition.makeOutput() is Paster)
        #expect(Edition.result.contains("cursor") && Edition.permissions.contains("Accessibility"))
    }
    #endif
}
