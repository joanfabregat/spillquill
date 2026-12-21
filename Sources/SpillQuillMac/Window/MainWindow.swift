import AppKit
import SwiftUI
import SpillQuillCore

/// The transcripts, with a record button to dictate into the window, and the statistics at the side.
@MainActor
final class MainWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow

    init(
        model: WindowModel, transcripts: TranscriptsModel, statistics: StatisticsModel, history: HistoryForm,
        shortcut: GlobalShortcut
    ) {
        let view = MainView(
            window: model, transcripts: transcripts, statistics: statistics, history: history, shortcut: shortcut
        )
        let hosting = NSHostingController(rootView: view)
        hosting.sceneBridgingOptions = [.title, .toolbars]
        hosting.sizingOptions = .minSize
        window = NSWindow(contentViewController: hosting)
        super.init()
        model.onStatisticsToggled = { [weak self] in self?.makeRoom(for: $0) }
        window.title = "SpillQuill"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 960, height: 660))
        window.center()
        window.setFrameAutosaveName("Main")
    }

    /// Wider by the width of the statistics panel, or narrower again, as far as the screen allows.
    private func makeRoom(for opens: Bool) {
        var frame = window.frame
        let change = MainView.panelWidth + 1
        if opens {
            let visible = window.screen?.visibleFrame ?? frame
            let added = min(change, max(0, visible.maxX - frame.maxX) + max(0, frame.minX - visible.minX))
            frame.size.width += added
            frame.origin.x = min(frame.origin.x, visible.maxX - frame.width)
        } else {
            frame.size.width = max(window.minSize.width, frame.width - change)
        }
        window.setFrame(frame, display: true, animate: true)
    }

    func show() {
        Alerts.bringToFront(window)
    }

    var isOpen: Bool { window.isVisible }
    var isKey: Bool { window.isKeyWindow }

    /// Command-Q, while the window is open: quitting can look like closing the window, as SpillQuill keeps running
    /// in the menu bar. Closing the window does not ask.
    func askToCloseOrQuit() { Self.askToCloseOrQuit(window) }

    static func askToCloseOrQuit(_ window: NSWindow) {
        // Already asking, or waiting for another answer.
        guard window.attachedSheet == nil else { return NSSound.beep() }
        window.makeKeyAndOrderFront(nil)
        closeOrQuitAlert().beginSheetModal(for: window) { [window] response in
            switch response {
            case .alertFirstButtonReturn: window.close()
            case .alertSecondButtonReturn: NSApp.terminate(nil)
            default: break
            }
        }
    }

    static func closeOrQuitAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Do you want to close the window or quit SpillQuill entirely?"
        alert.informativeText = """
            If you close the window, SpillQuill keeps running in the menu bar, ready for your next dictation.

            If you quit SpillQuill entirely, your shortcut stops working until you open SpillQuill again.
            """
        alert.addButton(withTitle: "Close Window")
        alert.addButton(withTitle: "Quit SpillQuill")
        // Escape keeps the window open.
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        return alert
    }

    func windowWillClose(_ notification: Notification) {
        Alerts.windowWillClose(window)
    }
}
