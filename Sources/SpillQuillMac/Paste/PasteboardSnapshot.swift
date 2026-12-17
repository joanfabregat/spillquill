#if FullEdition
import AppKit

/// A copy of everything on a pasteboard, in every format, so that it can be put back.
struct PasteboardSnapshot {
    private let items: [[(type: NSPasteboard.PasteboardType, data: Data)]]

    /// Returns nil when there is something on the pasteboard but macOS does not let the app read it.
    @MainActor
    init?(of pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }.filter { !$0.isEmpty }
        if items.isEmpty, !(pasteboard.types ?? []).isEmpty { return nil }
    }

    @MainActor
    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects(items.map { contents in
            let item = NSPasteboardItem()
            for (type, data) in contents { item.setData(data, forType: type) }
            return item
        })
    }
}
#endif
