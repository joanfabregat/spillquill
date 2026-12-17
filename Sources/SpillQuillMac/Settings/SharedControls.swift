import ServiceManagement
import SwiftUI

// Used by the settings and by the setup of the first launch.

struct PermissionButton: View {
    let name: String
    let isAllowed: Bool
    let allow: @MainActor () -> Void

    var body: some View {
        if isAllowed {
            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        } else {
            Button("Allow…", action: allow).accessibilityLabel("Allow \(name)")
        }
    }
}

struct ShortcutButton: View {
    let recorder: ShortcutRecorder
    let shortcut: GlobalShortcut

    var body: some View {
        Button(recorder.isRecording ? "Type a shortcut…" : shortcut.current.displayText) {
            if recorder.isRecording { recorder.stop() } else { recorder.start() }
        }
        .accessibilityLabel("Dictation shortcut")
        .accessibilityValue(recorder.isRecording ? "Type a shortcut" : shortcut.current.displayText)
    }
}

struct LaunchAtLogin: View {
    let system: SystemStatus

    var body: some View {
        Toggle("Open SpillQuill at login", isOn: Binding(
            get: { system.loginItem == .enabled || system.loginItem == .requiresApproval },
            set: { system.setLaunchAtLogin($0) }
        ))
        if system.loginItem == .requiresApproval {
            NoteText("Allow SpillQuill in System Settings to finish turning this on.")
            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
        }
        ErrorText(message: system.loginItemError)
    }
}

struct LaunchCountToggle: View {
    let launches: LaunchCounter

    var body: some View {
        Toggle("Count when SpillQuill opens", isOn: Binding(
            get: { launches.isOn }, set: { launches.set($0) }
        ))
        NoteText("Tells the developer’s own server which version was opened, to learn how many people use it. "
            + "Like any server, it sees your IP address. It gets nothing that you say, write or set.")
    }
}

/// Where the accuracy figures come from.
struct AccuracyNote: View {
    var body: some View {
        HStack(spacing: 4) {
            NoteText("From our test with 100 recordings in English and French.")
            Link("How we compared them", destination: AppIdentity.accuracyTest).font(.callout)
        }
    }
}
