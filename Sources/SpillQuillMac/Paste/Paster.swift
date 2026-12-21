#if FullEdition
import AppKit
import SpillQuillCore

/// Puts text at the cursor. It types the text, which leaves the clipboard alone. Text with line breaks is pasted
/// instead, and so is all text in Safari. The old clipboard contents are put back afterwards.
@MainActor
final class Paster: TextOutput {
    /// Clipboard managers skip items with these marks. See https://nspasteboard.org
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    private let pasteboard: NSPasteboard
    private let keyboard: any PasteKeyboard
    private let restoreDelay: Duration
    private let losesTypedText: @MainActor () -> Bool
    /// The characters before the cursor, nil if unknown or not wanted.
    private let textBefore: @MainActor () async -> String?
    private var pendingRestore: (snapshot: PasteboardSnapshot, changeCount: Int, task: Task<Void, Never>)?

    /// Apps read the clipboard some time after Command-V arrives, and nothing tells us when. Most need a few
    /// milliseconds, but busy browser-based apps can need several hundred, and restoring too early would paste
    /// the old contents. One second leaves a margin and is still shorter than any following dictation.
    init(
        pasteboard: NSPasteboard, keyboard: any PasteKeyboard, restoreDelay: Duration = .seconds(1),
        losesTypedText: @escaping @MainActor () -> Bool = Paster.isSafariInFront,
        textBefore: @escaping @MainActor () async -> String? = { nil }
    ) {
        self.pasteboard = pasteboard
        self.keyboard = keyboard
        self.restoreDelay = restoreDelay
        self.losesTypedText = losesTypedText
        self.textBefore = textBefore
    }

    /// Reads the app in front away from the main thread, as an app that does not answer can take a moment.
    static func textBeforeCursor() async -> String? {
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return await Task.detached { TextCursor.textBefore(frontApp: app, count: ContextFit.window) }.value
    }

    /// Google Docs in Safari keeps only the first two characters of typed text. Other pages in Safari don't need
    /// pasting, but which page is open is not known here.
    static func isSafariInFront() -> Bool {
        let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return id == "com.apple.Safari" || id == "com.apple.SafariTechnologyPreview"
    }

    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func paste(_ text: String) async -> PasteOutcome {
        // Let an earlier paste finish first. Otherwise its transcript would be saved as the "old" contents.
        await pendingRestore?.task.value
        guard keyboard.isAllowed else {
            copy(text)
            return .needsAccessibility
        }
        await keyboard.waitForModifierRelease()
        let text = ContextFit.fit(text, after: await textBefore())

        if !losesTypedText(), let typeable = TypeableText(text) {
            if await keyboard.type(typeable) { return .pasted }
            copy(text)
            return .failed
        }

        let snapshot = PasteboardSnapshot(of: pasteboard)
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString("", forType: Self.transientType)
        item.setString("", forType: Self.concealedType)
        // Keeps the passing transcript off the user's other devices (Universal Clipboard).
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.writeObjects([item])
        let changeCount = pasteboard.changeCount

        guard keyboard.sendPaste() else {
            copy(text)
            return .failed
        }
        if let snapshot { scheduleRestore(of: snapshot, ifChangeCountIs: changeCount) }
        return .pasted
    }

    /// For quitting, when there is no time left to wait.
    func restoreNow() {
        guard let pendingRestore else { return }
        pendingRestore.task.cancel()
        self.pendingRestore = nil
        // Anything copied since our write belongs to the user and must stay.
        if pasteboard.changeCount == pendingRestore.changeCount {
            pendingRestore.snapshot.restore(to: pasteboard)
        }
    }

    private func scheduleRestore(of snapshot: PasteboardSnapshot, ifChangeCountIs changeCount: Int) {
        let task = Task {
            try? await Task.sleep(for: restoreDelay)
            guard !Task.isCancelled else { return }
            restoreNow()
        }
        pendingRestore = (snapshot, changeCount, task)
    }
}
#endif
