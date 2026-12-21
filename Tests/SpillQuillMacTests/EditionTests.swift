import AppKit
import Testing
import SpillQuillCore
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
        #expect(Edition.makeOutput(settings: AppSettings(defaults: TemporaryDefaults().defaults)) is ClipboardOutput)
        #expect(Edition.locateCursor(frontApp: ProcessInfo.processInfo.processIdentifier) == nil)
    }

    @Test func storeEditionDoesNotPromiseToType() {
        #expect(!Edition.result.contains("cursor"))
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
        #expect(Edition.makeOutput(settings: AppSettings(defaults: TemporaryDefaults().defaults)) is Paster)
        #expect(Edition.result.contains("cursor"))
    }
    #endif
}
