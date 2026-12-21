import SwiftUI
import SpillQuillCore

/// How to start a dictation, and what it records with.
struct DictationSettings: View {
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let shortcut: GlobalShortcut
    let microphone: MicrophoneChoice
    let settings: AppSettings
    let fix: @MainActor (Problem.Remedy) -> Void

    var body: some View {
        Form {
            Section {
                if Edition.usesAccessibility {
                    Picker(selection: usesGlobeKey) {
                        Text("Globe key").tag(true)
                        Text("Keyboard shortcut").tag(false)
                    } label: {
                        IconLabel("Dictation key", symbol: "globe", color: .orange)
                    }
                }
                if usesGlobeKey.wrappedValue { globeKeyNotes } else { customShortcut }
                ErrorText(message: shortcut.errorMessage)
                if shortcut.waiting != nil {
                    Button("Allow Accessibility…") { fix(.accessibilityPermission) }
                }
                MicrophonePicker(microphone: microphone) {
                    IconLabel("Microphone", symbol: "mic.fill", color: .red, note: microphone.note)
                }
                BluetoothWarningText(microphone: microphone)
            }
            if Edition.usesAccessibility {
                Section {
                    Toggle(isOn: Binding(get: { settings.fitsContext }, set: { settings.setFitsContext($0) })) {
                        IconLabel(
                            "Context awareness", symbol: "text.cursor", color: .teal,
                            note: "Adds a space or a capital letter to fit the text before the cursor. SpillQuill "
                                + "reads only the last few characters there, on this Mac."
                        )
                    }
                }
            }
            Section {
                LabeledContent {
                    Text("Records until you let go")
                } label: {
                    IconLabel("Hold", symbol: "hand.point.up.left.fill", color: .blue)
                }
                LabeledContent {
                    Text("Records hands-free until you press once more")
                } label: {
                    IconLabel("Press twice", symbol: "repeat", color: .green)
                }
                LabeledContent {
                    Text("Cancels the recording or transcription")
                } label: {
                    IconLabel("Escape", symbol: "escape", color: .gray)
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
        LabeledContent {
            ShortcutButton(recorder: recorder, shortcut: shortcut)
        } label: {
            IconLabel("Shortcut", symbol: "command", color: .orange)
        }
    }

    @ViewBuilder private var globeKeyNotes: some View {
        if system.macOSUsesGlobeKey {
            NoteText("If macOS also reacts to this key, set “Press Globe key to” to “Do Nothing” in Keyboard settings.")
            Button("Open Keyboard Settings…", action: SystemSettings.openKeyboard)
        }
        NoteText("If another dictation app uses the Globe key, turn it off there, or both will record.")
    }
}

/// The same choices as in the menu bar.
struct MicrophonePicker<Title: View>: View {
    let microphone: MicrophoneChoice
    @ViewBuilder let label: Title

    var body: some View {
        let connected = microphone.connected
        Picker(selection: selection) {
            Text("System Default" + (microphone.systemDefault.map { " (\($0.name))" } ?? "")).tag(String?.none)
            ForEach(connected) { Text($0.name).tag(String?.some($0.id)) }
            // Kept for when it comes back.
            if let selected = microphone.selected, !connected.contains(where: { $0.id == selected.id }) {
                Text("\(selected.name) (not connected)").tag(String?.some(selected.id))
            }
        } label: {
            label
        }
        if connected.isEmpty, microphone.systemDefault == nil {
            ErrorText(message: "No microphone found.")
        }
    }

    private var selection: Binding<String?> {
        Binding(
            get: { microphone.selected?.id },
            set: { id in
                guard let id else { return microphone.select(nil) }
                if let found = microphone.connected.first(where: { $0.id == id }) { microphone.select(found) }
            }
        )
    }
}

private extension MicrophoneChoice {
    var note: String {
        if let selected, connectedSelection == nil {
            "\(selected.name) is not connected, so the system default is used until it is."
        } else {
            "Only for SpillQuill. Your Mac's sound settings stay as they are."
        }
    }
}

/// Suggests the Mac's own microphone, or one with a cable, instead of AirPods and the like.
struct BluetoothWarningText: View {
    let microphone: MicrophoneChoice

    var body: some View {
        if let warning = microphone.bluetoothWarning {
            HStack(spacing: 12) {
                Label {
                    Text(warning.text).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                .font(.callout)
                Spacer(minLength: 0)
                if let builtIn = warning.builtIn {
                    Button("Use \(builtIn.name)") { microphone.select(builtIn) }
                }
            }
        }
    }
}
