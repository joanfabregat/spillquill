import ServiceManagement
import SwiftUI
import SpillQuillCore

struct GeneralSettings: View {
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let shortcut: GlobalShortcut
    let sync: SettingsSync?
    let updates: Updates?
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
                Toggle("Open SpillQuill at login", isOn: launchAtLogin)
                if system.loginItem == .requiresApproval {
                    NoteText("Allow SpillQuill in System Settings to finish turning this on.")
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                ErrorText(message: system.loginItemError)
            }
            if let sync { SyncSettings(sync: sync) }
            if let updates { UpdateSettings(updates: updates) }
            Section("Permissions") {
                permission(
                    "Microphone", note: "To record while you dictate.", isAllowed: system.microphone == .allowed
                ) {
                    if system.microphone == .undecided {
                        Task { await system.requestMicrophone() }
                    } else {
                        fix(.microphonePermission)
                    }
                }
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
            get: { (shortcut.waiting ?? shortcut.current) == .globe },
            set: { shortcut.change(to: $0 ? .globe : .standard) }
        )
    }

    @ViewBuilder private var customShortcut: some View {
        LabeledContent("Shortcut") {
            Button(recorder.isRecording ? "Type a shortcut…" : shortcut.current.displayText) {
                if recorder.isRecording { recorder.stop() } else { recorder.start() }
            }
            .accessibilityLabel("Dictation shortcut")
            .accessibilityValue(recorder.isRecording ? "Type a shortcut" : shortcut.current.displayText)
        }
    }

    @ViewBuilder private var globeKeyNotes: some View {
        if GlobeKeySetting.isUsedByMacOS {
            NoteText("If macOS also reacts to this key, set “Press Globe key to” to “Do Nothing” in Keyboard settings.")
            Button("Open Keyboard Settings…", action: SystemSettings.openKeyboard)
        }
        NoteText("If another dictation app uses the Globe key, turn it off there, or both will record.")
    }

    private var launchAtLogin: Binding<Bool> {
        Binding(
            get: { system.loginItem == .enabled || system.loginItem == .requiresApproval },
            set: { system.setLaunchAtLogin($0) }
        )
    }

    private func permission(
        _ name: String, note: String, isAllowed: Bool, allow: @escaping @MainActor () -> Void
    ) -> some View {
        LabeledContent {
            if isAllowed {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Allow…", action: allow).accessibilityLabel("Allow \(name)")
            }
        } label: {
            Text(name)
            NoteText(note)
        }
    }
}
