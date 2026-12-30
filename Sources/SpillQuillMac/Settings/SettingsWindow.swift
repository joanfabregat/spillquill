import AppKit
import Observation
import SwiftUI
import SpillQuillCore

enum SettingsPage: CaseIterable, Identifiable {
    case general, dictation, vendors, languages, vocabulary, replacements, corrections, privacy, permissions

    /// The sidebar, in groups. The first group has no heading.
    static let groups: [(title: String?, pages: [SettingsPage])] = [
        (nil, [.general]),
        ("Speech", [.dictation, .vendors, .languages, .vocabulary, .replacements, .corrections]),
        ("Privacy & Access", [.privacy, .permissions]),
    ]

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .dictation: "Recording"
        case .vendors: "Speech to Text"
        case .languages: "Languages"
        case .vocabulary: "Personal Dictionary"
        case .replacements: "Replacements"
        case .corrections: "Corrections"
        case .privacy: "Privacy"
        case .permissions: "Permissions"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape.fill"
        case .dictation: "mic.fill"
        case .vendors: "waveform"
        case .languages: "globe"
        case .vocabulary: "text.book.closed.fill"
        case .replacements: "arrow.left.arrow.right"
        case .corrections: "checkmark"
        case .privacy: "hand.raised.fill"
        case .permissions: "lock.shield.fill"
        }
    }

    /// As in System Settings, each page has a colour of its own.
    var color: Color {
        switch self {
        case .general: .gray
        case .dictation: .red
        case .vendors: .purple
        case .languages: .blue
        case .vocabulary: .orange
        case .replacements: .green
        case .corrections: .pink
        case .privacy: .indigo
        case .permissions: Color(white: 0.4)
        }
    }
}

@MainActor
@Observable
final class SettingsNavigation {
    var page: SettingsPage? = .general
}

/// All settings, in a window of their own with a sidebar, like System Settings.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let navigation = SettingsNavigation()
    private let system: SystemStatus
    private let shortcutRecorder: ShortcutRecorder

    init(
        settings: AppSettings, history: HistoryForm, shortcut: GlobalShortcut, vendors: VendorSetup,
        corrections: CorrectionModel?, sync: SettingsSync?, keySync: KeySync?, icons: MenuBarIconChoice, updates: Updates?, microphone: MicrophoneChoice,
        system: SystemStatus,
        selectVendor: @escaping @MainActor (Vendor) -> Void,
        fix: @escaping @MainActor (Problem.Remedy) -> Void
    ) {
        self.system = system
        shortcutRecorder = ShortcutRecorder(shortcut: shortcut)
        let view = SettingsView(
            navigation: navigation, system: system, recorder: shortcutRecorder,
            languages: LanguagesForm(settings: settings), vocabulary: VocabularyForm(settings: settings),
            replacements: ReplacementsForm(settings: settings), history: history,
            shortcut: shortcut, vendors: vendors, corrections: corrections, sync: sync, keySync: keySync, icons: icons,
            updates: updates, microphone: microphone, settings: settings, selectVendor: selectVendor, fix: fix
        )
        let hosting = NSHostingController(rootView: view)
        hosting.sceneBridgingOptions = [.title, .toolbars]
        hosting.sizingOptions = .minSize
        window = NSWindow(contentViewController: hosting)
        super.init()
        window.title = "Settings"
        // The sidebar reaches the top of the window, as it does in Apple's own apps.
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 760, height: 560))
        window.center()
        window.setFrameAutosaveName("Settings")
    }

    func show(_ page: SettingsPage? = nil) {
        if let page { navigation.page = page }
        system.refresh()
        Alerts.bringToFront(window)
    }

    var isOpen: Bool { window.isVisible }
    var isKey: Bool { window.isKeyWindow }

    func askToCloseOrQuit() { MainWindow.askToCloseOrQuit(window) }

    func refresh() { system.refresh() }

    func windowDidResignKey(_ notification: Notification) {
        shortcutRecorder.stop()
    }

    func windowWillClose(_ notification: Notification) {
        shortcutRecorder.stop()
        Alerts.windowWillClose(window)
    }
}

struct SettingsView: View {
    @Bindable var navigation: SettingsNavigation
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let languages: LanguagesForm
    let vocabulary: VocabularyForm
    let replacements: ReplacementsForm
    let history: HistoryForm
    let shortcut: GlobalShortcut
    let vendors: VendorSetup
    let corrections: CorrectionModel?
    let sync: SettingsSync?
    let keySync: KeySync?
    let icons: MenuBarIconChoice
    let updates: Updates?
    let microphone: MicrophoneChoice
    let settings: AppSettings
    let selectVendor: @MainActor (Vendor) -> Void
    let fix: @MainActor (Problem.Remedy) -> Void

    // Only standard containers and controls, which take on Liquid Glass by themselves where macOS has it.
    var body: some View {
        NavigationSplitView {
            List(selection: $navigation.page) {
                ForEach(SettingsPage.groups, id: \.pages) { group in
                    if let title = group.title {
                        Section(title) { ForEach(group.pages) { row($0) } }
                    } else {
                        ForEach(group.pages) { row($0) }
                    }
                }
            }
            .frame(minWidth: 200)
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            detail.navigationTitle((navigation.page ?? .general).title)
        }
        .frame(minWidth: 680, minHeight: 460)
        .onChange(of: navigation.page) { recorder.stop() }
    }

    private func row(_ page: SettingsPage) -> some View {
        Label {
            Text(page.title)
        } icon: {
            SettingIcon(symbol: page.symbolName, color: page.color)
        }
        .tag(page)
    }

    @ViewBuilder private var detail: some View {
        switch navigation.page ?? .general {
        case .general:
            GeneralSettings(system: system, sync: sync, keySync: keySync, icons: icons, updates: updates)
        case .dictation:
            DictationSettings(
                system: system, recorder: recorder, shortcut: shortcut, microphone: microphone, settings: settings, fix: fix
            )
        case .vendors:
            VendorSettings(setup: vendors, select: selectVendor)
        case .languages: LanguageSettings(form: languages)
        case .vocabulary: VocabularySettings(form: vocabulary)
        case .replacements: ReplacementSettings(form: replacements)
        case .corrections: CorrectionSettings(model: corrections)
        case .privacy: PrivacySettings(
                form: history, vendor: vendors.choice.current, usesICloud: sync?.isOn ?? false, syncsKeys: keySync?.isSyncing ?? false
            )
        case .permissions: PermissionSettings(system: system, fix: fix)
        }
    }
}
