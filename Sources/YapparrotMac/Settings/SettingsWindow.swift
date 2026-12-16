import AppKit
import Observation
import SwiftUI
import YapparrotCore

enum SettingsTab {
    case general, openAI, vocabulary, replacements, privacy
}

@MainActor
@Observable
final class SettingsNavigation {
    var tab = SettingsTab.general
    var showsWelcome = false
}

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let navigation = SettingsNavigation()
    private let system = SystemStatus()
    private let shortcutRecorder: ShortcutRecorder

    init(
        settings: AppSettings, history: HistoryStore, shortcut: GlobalShortcut, apiKey: APIKeyModel,
        fix: @escaping @MainActor (Problem.Remedy) -> Void
    ) {
        shortcutRecorder = ShortcutRecorder(shortcut: shortcut)
        let view = SettingsView(
            navigation: navigation, system: system, recorder: shortcutRecorder,
            languages: LanguagesForm(settings: settings), vocabulary: VocabularyForm(settings: settings),
            replacements: ReplacementsForm(settings: settings), history: HistoryForm(history: history),
            shortcut: shortcut, apiKey: apiKey, fix: fix
        )
        window = NSWindow(contentViewController: NSHostingController(rootView: view))
        super.init()
        window.title = "Yapparrot Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
    }

    func show(_ tab: SettingsTab? = nil) {
        if let tab { navigation.tab = tab }
        system.refresh()
        // Without a Dock icon, the window would otherwise open behind the current app.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func showWelcome() {
        navigation.showsWelcome = true
        show(.openAI)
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
    }
}
