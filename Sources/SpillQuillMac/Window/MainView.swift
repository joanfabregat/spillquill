import SwiftUI
import SpillQuillCore

struct MainView: View {
    @Bindable var navigation: Navigation
    let transcripts: TranscriptsModel
    let statistics: StatisticsModel
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let languages: LanguagesForm
    let vocabulary: VocabularyForm
    let replacements: ReplacementsForm
    let history: HistoryForm
    let shortcut: GlobalShortcut
    let vendors: VendorSetup
    let sync: SettingsSync?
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
                row(.transcripts)
                row(.statistics)
                Section("Settings") {
                    ForEach(Page.settings) { row($0) }
                }
            }
            .frame(minWidth: 190)
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            detail.navigationTitle((navigation.page ?? .transcripts).title)
        }
        .frame(minWidth: 720, minHeight: 480)
        .onChange(of: navigation.page) { recorder.stop() }
    }

    private func row(_ page: Page) -> some View {
        Label(page.title, systemImage: page.symbolName).tag(page)
    }

    @ViewBuilder private var detail: some View {
        switch navigation.page ?? .transcripts {
        case .transcripts: TranscriptsView(model: transcripts, history: history, shortcut: shortcut)
        case .statistics: StatisticsView(model: statistics)
        case .general:
            GeneralSettings(system: system, sync: sync, icons: icons, updates: updates)
        case .dictation:
            DictationSettings(
                system: system, recorder: recorder, shortcut: shortcut, microphone: microphone, settings: settings, fix: fix
            )
        case .vendors:
            VendorSettings(setup: vendors, select: selectVendor)
        case .languages: LanguageSettings(form: languages)
        case .vocabulary: VocabularySettings(form: vocabulary)
        case .replacements: ReplacementSettings(form: replacements)
        case .privacy: PrivacySettings(
                form: history, vendor: vendors.choice.current, usesICloud: sync?.isOn ?? false
            )
        case .permissions: PermissionSettings(system: system, fix: fix)
        }
    }
}

/// A validation or failure message. Shows nothing when there is none.
struct ErrorText: View {
    let message: String?

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct NoteText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
