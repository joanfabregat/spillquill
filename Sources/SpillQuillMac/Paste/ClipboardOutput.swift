import AppKit

/// Leaves the text on the clipboard, for the user to paste. For the edition that may not type into other apps.
@MainActor
final class ClipboardOutput: TextOutput {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
    }

    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func paste(_ text: String) async -> PasteOutcome {
        copy(text)
        return .copied
    }
}
