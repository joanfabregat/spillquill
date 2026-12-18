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
        Toggle(isOn: Binding(
            get: { system.loginItem == .enabled || system.loginItem == .requiresApproval },
            set: { system.setLaunchAtLogin($0) }
        )) {
            IconLabel("Open SpillQuill at login", symbol: "power", color: .gray)
        }
        if system.loginItem == .requiresApproval {
            NoteText("Allow SpillQuill in System Settings to finish turning this on.")
            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
        }
        ErrorText(message: system.loginItemError)
    }
}

/// Where the accuracy figures come from.
struct AccuracyNote: View {
    var body: some View {
        // The link is part of the sentence, so that it follows the text however the line wraps.
        Text(Self.text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static var text: AttributedString {
        var link = AttributedString("How we compared them")
        link.link = AppIdentity.accuracyTest
        return AttributedString("Accuracy is from our own test with 100 recordings in English and French. ") + link
    }
}

/// A white symbol on a colored square, as in System Settings.
struct SettingIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(color.gradient, in: .rect(cornerRadius: 6))
            .accessibilityHidden(true)
    }
}

/// The label of a settings row: its icon, its title, and a note under the title if there is one.
struct IconLabel: View {
    let title: String
    let symbol: String
    let color: Color
    var note: String?

    init(_ title: String, symbol: String, color: Color, note: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.note = note
    }

    var body: some View {
        HStack(spacing: 10) {
            SettingIcon(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let note { NoteText(note) }
            }
        }
    }
}
