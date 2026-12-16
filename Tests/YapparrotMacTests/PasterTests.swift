import AppKit
import Testing
@testable import YapparrotMac

/// Uses a private pasteboard, never the real clipboard.
@MainActor
final class PasterTests {
    private let pasteboard = NSPasteboard.withUniqueName()
    private let keyboard = FakeKeyboard()
    private let customType = NSPasteboard.PasteboardType("com.example.custom")

    isolated deinit { pasteboard.releaseGlobally() }

    private func makePaster(delay: Duration = .milliseconds(30)) -> Paster {
        Paster(pasteboard: pasteboard, keyboard: keyboard, restoreDelay: delay)
    }

    private func fillWithTwoItems() {
        let first = NSPasteboardItem()
        first.setString("Old", forType: .string)
        first.setData(Data([0, 1, 2, 255]), forType: customType)
        let second = NSPasteboardItem()
        second.setData(Data([9, 8]), forType: .png)
        pasteboard.clearContents()
        pasteboard.writeObjects([first, second])
    }

    private func expectTwoItems() {
        let items = pasteboard.pasteboardItems ?? []
        #expect(items.count == 2)
        #expect(items.first?.string(forType: .string) == "Old")
        #expect(items.first?.data(forType: customType) == Data([0, 1, 2, 255]))
        #expect(items.last?.data(forType: .png) == Data([9, 8]))
    }

    @Test func snapshotRestoresEveryItemAndType() throws {
        fillWithTwoItems()
        let snapshot = try #require(PasteboardSnapshot(of: pasteboard))
        pasteboard.clearContents()
        pasteboard.setString("New", forType: .string)
        snapshot.restore(to: pasteboard)
        expectTwoItems()
    }

    @Test func emptyClipboardBecomesEmptyAgain() throws {
        pasteboard.clearContents()
        let snapshot = try #require(PasteboardSnapshot(of: pasteboard))
        pasteboard.setString("New", forType: .string)
        snapshot.restore(to: pasteboard)
        #expect((pasteboard.pasteboardItems ?? []).isEmpty)
    }

    @Test func pastesThenRestores() async {
        fillWithTwoItems()
        var seen: String?
        var types: [NSPasteboard.PasteboardType] = []
        keyboard.onSend = { [pasteboard] in
            seen = pasteboard.string(forType: .string)
            types = pasteboard.types ?? []
        }
        #expect(await makePaster().paste("Dictated") == .pasted)
        #expect(seen == "Dictated")
        #expect(types.contains(Paster.transientType))
        #expect(types.contains(Paster.concealedType))
        #expect(await eventually { pasteboard.string(forType: .string) == "Old" })
        expectTwoItems()
    }

    @Test func keepsWhatWasCopiedInTheMeantime() async throws {
        fillWithTwoItems()
        let paster = makePaster()
        _ = await paster.paste("Dictated")
        pasteboard.clearContents()
        pasteboard.setString("Copied by the user", forType: .string)
        try await Task.sleep(for: .milliseconds(150))
        #expect(pasteboard.string(forType: .string) == "Copied by the user")
    }

    @Test func twoQuickPastesRestoreTheOriginal() async {
        fillWithTwoItems()
        let paster = makePaster()
        _ = await paster.paste("First")
        _ = await paster.paste("Second")
        #expect(pasteboard.string(forType: .string) == "Second")
        #expect(await eventually { pasteboard.string(forType: .string) == "Old" })
        expectTwoItems()
    }

    @Test func quittingRestoresAtOnce() async {
        fillWithTwoItems()
        let paster = makePaster(delay: .seconds(60))
        _ = await paster.paste("Dictated")
        paster.restoreNow()
        expectTwoItems()
    }

    @Test func leavesTheTextOnTheClipboardWithoutPermission() async {
        keyboard.isAllowed = false
        var didSend = false
        keyboard.onSend = { didSend = true }
        #expect(await makePaster().paste("Dictated") == .needsAccessibility)
        #expect(!didSend)
        #expect(pasteboard.string(forType: .string) == "Dictated")
        #expect(pasteboard.types?.contains(Paster.transientType) == false)
    }

    @Test func leavesTheTextOnTheClipboardWhenPastingFails() async {
        keyboard.canSend = false
        #expect(await makePaster().paste("Dictated") == .failed)
        #expect(pasteboard.string(forType: .string) == "Dictated")
        #expect(pasteboard.types?.contains(Paster.concealedType) == false)
    }
}
