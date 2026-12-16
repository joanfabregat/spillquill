import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let shortcut: GlobalShortcut
    let fix: @MainActor (Problem.Remedy) -> Void

    var body: some View {
        Form {
            Section("Shortcut") {
                LabeledContent("Start and stop dictation") {
                    Button(recorder.isRecording ? "Type a shortcut…" : shortcut.current.displayText) {
                        if recorder.isRecording { recorder.stop() } else { recorder.start() }
                    }
                    .accessibilityLabel("Dictation shortcut")
                    .accessibilityValue(recorder.isRecording ? "Type a shortcut" : shortcut.current.displayText)
                }
                NoteText("Click to change it. While recording, press Escape to cancel.")
                ErrorText(message: shortcut.errorMessage)
            }
            Section("Startup") {
                Toggle("Open Yapparrot at login", isOn: launchAtLogin)
                if system.loginItem == .requiresApproval {
                    NoteText("Allow Yapparrot in System Settings to finish turning this on.")
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                ErrorText(message: system.loginItemError)
            }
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
                permission(
                    "Accessibility",
                    note: "To paste the text for you. Without it, the text is put on the clipboard. "
                        + "macOS may also ask about the clipboard, so that its contents can be put back after a paste.",
                    isAllowed: system.canPaste
                ) { fix(.accessibilityPermission) }
            }
        }
        .formStyle(.grouped)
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
