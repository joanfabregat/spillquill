#if FullEdition
import AppKit
import Testing
@testable import SpillQuillMac

/// Uses a private pasteboard, never the real clipboard.
@MainActor
final class PasterTests {
    private let pasteboard = NSPasteboard.withUniqueName()
    private let keyboard = FakeKeyboard()
    private static let lines = "Dictated\ntext"
    private let customType = NSPasteboard.PasteboardType("com.example.custom")

    isolated deinit { pasteboard.releaseGlobally() }

    private func makePaster(delay: Duration = .milliseconds(30), losesTypedText: Bool = false) -> Paster {
        Paster(pasteboard: pasteboard, keyboard: keyboard, restoreDelay: delay, losesTypedText: { losesTypedText })
    }

    /// Google Docs in Safari keeps only the first two characters of typed text.
    @Test func pastesInSafari() async {
        var pasted: String?
        keyboard.onSend = { [pasteboard] in pasted = pasteboard.string(forType: .string) }
        #expect(await makePaster(losesTypedText: true).paste("Dictated text") == .pasted)
        #expect(keyboard.typed.isEmpty)
        #expect(pasted == "Dictated text")
    }

    @Test func fitsTheTextBeforeTheCursor() async {
        let paster = Paster(pasteboard: pasteboard, keyboard: keyboard, losesTypedText: { false }, textBefore: { "end" })
        #expect(await paster.paste("The next part.") == .pasted)
        #expect(keyboard.typed == [" the next part."])
    }

    @Test func leavesTheTextAloneWhenTheContextIsUnknown() async {
        #expect(await makePaster().paste("dictated text") == .pasted)
        #expect(keyboard.typed == ["dictated text"])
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

    @Test func typesWithoutTouchingTheClipboard() async {
        fillWithTwoItems()
        let changeCount = pasteboard.changeCount
        #expect(await makePaster().paste("Dictated text") == .pasted)
        #expect(keyboard.typed == ["Dictated text"])
        #expect(pasteboard.changeCount == changeCount)
    }

    @Test func leavesTheTextOnTheClipboardWhenTypingFails() async {
        keyboard.canSend = false
        #expect(await makePaster().paste("Dictated text") == .failed)
        #expect(pasteboard.string(forType: .string) == "Dictated text")
    }

    @Test(arguments: ["one\ntwo", "one\r\ntwo", "one\ttwo", "one\u{2028}two", "one\u{1B}two"])
    func doesNotTypeLineBreaksOrControlKeys(text: String) {
        #expect(TypeableText(text) == nil)
    }

    @Test func typesLongTextInPiecesWithoutSplittingCharacters() throws {
        let text = String(repeating: "L’été, déjà 👩‍👩‍👧‍👦 et e\u{301}. ", count: 30)
        let pieces = try #require(TypeableText(text)).pieces
        #expect(pieces.joined() == text)
        #expect(pieces.reduce(0) { $0 + $1.count } == text.count)
        #expect(pieces.allSatisfy { $0.utf16.count <= TypeableText.maximumLength })
    }

    /// Nothing is sent to the system: the key presses go straight to a text view.
    @Test func keyPressesTypeTheirText() throws {
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        let text = "Voilà : “déjà vu” 👩‍👩‍👧‍👦, ça coûte 12 €. Straße, 日本語"
        for piece in try #require(TypeableText(text)).pieces {
            let press = try #require(SystemKeyboard.keyPress(typing: piece))
            #expect(press.count == 2)
            view.keyDown(with: try #require(NSEvent(cgEvent: press[0])))
        }
        #expect(view.string == text)
    }

    @Test func pastesThenRestores() async {
        fillWithTwoItems()
        var seen: String?
        var types: [NSPasteboard.PasteboardType] = []
        keyboard.onSend = { [pasteboard] in
            seen = pasteboard.string(forType: .string)
            types = pasteboard.types ?? []
        }
        #expect(await makePaster().paste(Self.lines) == .pasted)
        #expect(seen == Self.lines)
        #expect(types.contains(Paster.transientType))
        #expect(types.contains(Paster.concealedType))
        #expect(await eventually { pasteboard.string(forType: .string) == "Old" })
        expectTwoItems()
    }

    @Test func keepsWhatWasCopiedInTheMeantime() async throws {
        fillWithTwoItems()
        let paster = makePaster()
        _ = await paster.paste(Self.lines)
        pasteboard.clearContents()
        pasteboard.setString("Copied by the user", forType: .string)
        try await Task.sleep(for: .milliseconds(150))
        #expect(pasteboard.string(forType: .string) == "Copied by the user")
    }

    @Test func twoQuickPastesRestoreTheOriginal() async {
        fillWithTwoItems()
        let paster = makePaster()
        _ = await paster.paste("First\nline")
        _ = await paster.paste("Second\nline")
        #expect(pasteboard.string(forType: .string) == "Second\nline")
        #expect(await eventually { pasteboard.string(forType: .string) == "Old" })
        expectTwoItems()
    }

    @Test func quittingRestoresAtOnce() async {
        fillWithTwoItems()
        let paster = makePaster(delay: .seconds(60))
        _ = await paster.paste(Self.lines)
        paster.restoreNow()
        expectTwoItems()
    }

    @Test func leavesTheTextOnTheClipboardWithoutPermission() async {
        keyboard.isAllowed = false
        var didSend = false
        keyboard.onSend = { didSend = true }
        #expect(await makePaster().paste(Self.lines) == .needsAccessibility)
        #expect(!didSend)
        #expect(pasteboard.string(forType: .string) == Self.lines)
        #expect(pasteboard.types?.contains(Paster.transientType) == false)
    }

    @Test func leavesTheTextOnTheClipboardWhenPastingFails() async {
        keyboard.canSend = false
        #expect(await makePaster().paste(Self.lines) == .failed)
        #expect(pasteboard.string(forType: .string) == Self.lines)
        #expect(pasteboard.types?.contains(Paster.concealedType) == false)
    }
}
#endif
