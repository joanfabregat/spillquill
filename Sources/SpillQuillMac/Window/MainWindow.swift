import AppKit
import Observation
import SwiftUI
import SpillQuillCore

enum Page: CaseIterable, Identifiable {
    case transcripts, statistics, general, dictation, vendors, languages, vocabulary, replacements, permissions, privacy

    static let settings = allCases.filter { $0 != .transcripts && $0 != .statistics }
    var id: Self { self }

    var title: String {
        switch self {
        case .transcripts: "Transcripts"
        case .statistics: "Statistics"
        case .general: "General"
        case .dictation: "Dictation"
        case .vendors: "Dictation Engine"
        case .languages: "Languages"
        case .vocabulary: "Personal Dictionary"
        case .replacements: "Replacements"
        case .privacy: "Privacy"
        case .permissions: "Permissions"
        }
    }

    var symbolName: String {
        switch self {
        case .transcripts: "text.bubble"
        case .statistics: "chart.bar"
        case .general: "gearshape"
        case .dictation: "mic"
        case .vendors: "waveform"
        case .languages: "globe"
        case .vocabulary: "text.book.closed"
        case .replacements: "arrow.left.arrow.right"
        case .privacy: "hand.raised"
        case .permissions: "lock.shield"
        }
    }
}

@MainActor
@Observable
final class Navigation {
    var page: Page? = .transcripts
}

/// Recent transcripts and all settings.
@MainActor
final class MainWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let navigation = Navigation()
    private let system = SystemStatus()
    private let shortcutRecorder: ShortcutRecorder

    init(
        settings: AppSettings, history: HistoryStore, usage: UsageStore, transcripts: TranscriptsModel,
        shortcut: GlobalShortcut, vendors: VendorSetup, sync: SettingsSync?,
        icons: MenuBarIconChoice, updates: Updates?, microphone: MicrophoneChoice,
        selectVendor: @escaping @MainActor (Vendor) -> Void,
        fix: @escaping @MainActor (Problem.Remedy) -> Void
    ) {
        shortcutRecorder = ShortcutRecorder(shortcut: shortcut)
        let view = MainView(
            navigation: navigation, transcripts: transcripts, statistics: StatisticsModel(usage: usage),
            system: system, recorder: shortcutRecorder,
            languages: LanguagesForm(settings: settings), vocabulary: VocabularyForm(settings: settings),
            replacements: ReplacementsForm(settings: settings), history: HistoryForm(history: history),
            shortcut: shortcut, vendors: vendors, sync: sync, icons: icons, updates: updates,
            microphone: microphone, selectVendor: selectVendor, fix: fix
        )
        let hosting = NSHostingController(rootView: view)
        hosting.sceneBridgingOptions = [.title, .toolbars]
        hosting.sizingOptions = .minSize
        window = NSWindow(contentViewController: hosting)
        super.init()
        window.title = Page.transcripts.title
        // The sidebar reaches the top of the window, as it does in Apple's own apps.
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 820, height: 600))
        window.center()
        window.setFrameAutosaveName("Main")
    }

    func show(_ page: Page? = nil) {
        if let page { navigation.page = page }
        system.refresh()
        Alerts.bringToFront(window)
    }

    func refresh() {
        system.refresh()
    }

    func windowDidResignKey(_ notification: Notification) {
        shortcutRecorder.stop()
    }

    var isOpen: Bool { window.isVisible }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        askToCloseOrQuit()
        return false
    }

    /// Closing the window can look like quitting, and the other way around: SpillQuill keeps running in the menu bar.
    func askToCloseOrQuit() {
        // Already asking, or waiting for another answer.
        guard window.attachedSheet == nil else { return NSSound.beep() }
        window.makeKeyAndOrderFront(nil)
        Self.closeOrQuitAlert().beginSheetModal(for: window) { [window] response in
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
