import AppKit
import Observation
import SwiftUI
import SpillQuillCore

enum Page: CaseIterable, Identifiable {
    case transcripts, statistics, general, vendors, languages, vocabulary, replacements, privacy

    static let settings = allCases.filter { $0 != .transcripts && $0 != .statistics }
    var id: Self { self }

    var title: String {
        switch self {
        case .transcripts: "Transcripts"
        case .statistics: "Statistics"
        case .general: "General"
        case .vendors: "Transcription"
        case .languages: "Languages"
        case .vocabulary: "Vocabulary"
        case .replacements: "Replacements"
        case .privacy: "Privacy"
        }
    }

    var symbolName: String {
        switch self {
        case .transcripts: "text.bubble"
        case .statistics: "chart.bar"
        case .general: "gearshape"
        case .vendors: "waveform"
        case .languages: "globe"
        case .vocabulary: "text.book.closed"
        case .replacements: "arrow.left.arrow.right"
        case .privacy: "hand.raised"
        }
    }
}

@MainActor
@Observable
final class Navigation {
    var page: Page? = .transcripts
    var showsWelcome = false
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
        shortcut: GlobalShortcut, vendors: VendorSetup, sync: SettingsSync?, updates: Updates?,
        launches: LaunchCounter, selectVendor: @escaping @MainActor (Vendor) -> Void,
        fix: @escaping @MainActor (Problem.Remedy) -> Void
    ) {
        shortcutRecorder = ShortcutRecorder(shortcut: shortcut)
        let view = MainView(
            navigation: navigation, transcripts: transcripts, statistics: StatisticsModel(usage: usage),
            system: system, recorder: shortcutRecorder,
            languages: LanguagesForm(settings: settings), vocabulary: VocabularyForm(settings: settings),
            replacements: ReplacementsForm(settings: settings), history: HistoryForm(history: history),
            shortcut: shortcut, vendors: vendors, sync: sync, updates: updates, launches: launches,
            selectVendor: selectVendor, fix: fix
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
        // Shows the app in the Dock and in Command-Tab for as long as it has a window.
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        // In front of the other apps, even if macOS does not make this one active right away.
        window.orderFrontRegardless()
        Alerts.activateApp()
    }

    func showWelcome() {
        navigation.showsWelcome = true
        show(.vendors)
    }

    func refresh() {
        system.refresh()
    }

    func windowDidResignKey(_ notification: Notification) {
        shortcutRecorder.stop()
    }

    func windowWillClose(_ notification: Notification) {
        navigation.showsWelcome = false
        Alerts.returnToPreviousApp(closing: window)
        NSApp.setActivationPolicy(.accessory)
    }
}
