import SwiftUI
import SpillQuillCore

struct GeneralSettings: View {
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let shortcut: GlobalShortcut
    let sync: SettingsSync?
    let updates: Updates?
    let icons: MenuBarIconChoice
    let fix: @MainActor (Problem.Remedy) -> Void

    var body: some View {
        Form {
            Section("Dictation key") {
                if Edition.usesAccessibility {
                    Picker("Key", selection: usesGlobeKey) {
                        Text("Globe key \(Image(systemName: "globe"))").tag(true)
                        Text("Keyboard shortcut").tag(false)
                    }
                    .pickerStyle(.radioGroup)
                }
                if usesGlobeKey.wrappedValue { globeKeyNotes } else { customShortcut }
                ErrorText(message: shortcut.errorMessage)
                if shortcut.waiting != nil {
                    Button("Allow Accessibility…") { fix(.accessibilityPermission) }
                }
            }
            Section("How to dictate") {
                LabeledContent("Hold", value: "Records until you let go")
                LabeledContent("Press twice", value: "Records hands-free until you press once more")
                LabeledContent("Escape", value: "Cancels the recording")
            }
            Section("Startup") {
                LaunchAtLogin(system: system)
            }
            Section("Menu bar") {
                Picker("Icon", selection: Binding(get: { icons.current }, set: { icons.select($0) })) {
                    ForEach(MenuBarIcon.allCases) { icon in
                        Image(nsImage: icon.image(accessibilityDescription: icon.name)).tag(icon)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if let sync { SyncSettings(sync: sync) }
            if let updates { UpdateSettings(updates: updates) }
            Section("Permissions") {
                permission(
                    "Microphone", note: "To record while you dictate.", isAllowed: system.microphone == .allowed
                ) { system.allowMicrophone(fix: fix) }
                if Edition.usesAccessibility {
                    permission(
                        "Accessibility",
                        note: "To type the text for you, and to show that you are recording next to your cursor. "
                            + "Without it, the text is put on the clipboard. "
                            + "Text with line breaks is pasted, so macOS may ask about the clipboard, to put its "
                            + "contents back.",
                        isAllowed: system.canPaste
                    ) { fix(.accessibilityPermission) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var usesGlobeKey: Binding<Bool> {
        Binding(
            get: { shortcut.chosen == .globe },
            set: { shortcut.change(to: $0 ? .globe : .standard) }
        )
    }

    private var customShortcut: some View {
        LabeledContent("Shortcut") { ShortcutButton(recorder: recorder, shortcut: shortcut) }
    }

    @ViewBuilder private var globeKeyNotes: some View {
        if system.macOSUsesGlobeKey {
            NoteText("If macOS also reacts to this key, set “Press Globe key to” to “Do Nothing” in Keyboard settings.")
            Button("Open Keyboard Settings…", action: SystemSettings.openKeyboard)
        }
        NoteText("If another dictation app uses the Globe key, turn it off there, or both will record.")
    }

    private func permission(
        _ name: String, note: String, isAllowed: Bool, allow: @escaping @MainActor () -> Void
    ) -> some View {
        LabeledContent {
            PermissionButton(name: name, isAllowed: isAllowed, allow: allow)
        } label: {
            Text(name)
            NoteText(note)
        }
    }
}
