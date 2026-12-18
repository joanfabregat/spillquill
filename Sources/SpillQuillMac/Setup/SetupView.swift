import SwiftUI
import SpillQuillCore

struct SetupView: View {
    let flow: SetupFlow
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let shortcut: GlobalShortcut
    let microphone: MicrophoneChoice
    let check: MicrophoneCheck
    let selectVendor: @MainActor (Vendor) -> Void
    let fix: @MainActor (Problem.Remedy) -> Void
    let finish: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            switch flow.step {
            case .services: ServicesStep(flow: flow, select: selectVendor)
            case .permissions: PermissionsStep(system: system, microphone: microphone, check: check, fix: fix)
            case .key: KeyStep(system: system, recorder: recorder, shortcut: shortcut, fix: fix)
            case .trial: TrialStep(flow: flow, system: system, shortcut: shortcut, fix: fix)
            }
            Spacer(minLength: 0)
            buttons
        }
        .padding(24)
        .frame(width: 560)
        .frame(minHeight: 440)
        .onChange(of: flow.step) { recorder.stop() }
    }

    private var buttons: some View {
        HStack {
            if flow.step != .services { Button("Back") { flow.goBack() } }
            Text("Step \(flow.step.rawValue) of \(SetupFlow.Step.allCases.count)")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            if flow.step == .services, !flow.hasService { Button("Set Up Later") { flow.skip() } }
            if flow.step == .permissions, !system.missing.isEmpty {
                Button("Skip for Now") { flow.skip() }.buttonStyle(.link)
            }
            if flow.step == .trial {
                if system.missing.contains(.microphone) {
                    Button("Finish Anyway", action: finish)
                } else {
                    Button("Start Dictating", action: finish).buttonStyle(.borderedProminent)
                }
            } else {
                // Not the default button: Return belongs to the key field.
                Button("Continue") { flow.goOn() }
                    .buttonStyle(.borderedProminent)
                    .disabled(flow.step == .permissions && !system.missing.isEmpty)
            }
        }
        .controlSize(.large)
    }
}

private struct StepTitle: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Rows in a box with lines between them.
private struct Rows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Row<Trailing: View>: View {
    let symbolName: String
    let title: String
    let note: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName).font(.title3).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                NoteText(note)
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

private struct DoneLabel: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
    }
}

// MARK: - Where the speech becomes text

private struct ServicesStep: View {
    let flow: SetupFlow
    let select: @MainActor (Vendor) -> Void

    var body: some View {
        let setup = flow.vendors
        StepTitle(
            title: "Where should your speech become text?",
            text: "Set up one or more. You can switch between them in the menu bar."
        )
        Rows {
            // The one that needs no account comes first, then the most accurate.
            let online = Vendor.byAccuracy(setup.vendors.filter { $0 != .parakeet })
            ForEach(setup.vendors.filter { $0 == .parakeet } + online) { vendor in
                if let parakeet = setup.parakeet, vendor == .parakeet {
                    ParakeetRow(model: parakeet)
                } else if let apiKey = setup.apiKey(vendor) {
                    Divider()
                    OnlineRow(setup: setup, apiKey: apiKey)
                }
            }
        }
        if setup.parakeet?.isWorking == true {
            Label(
                "You can continue. The download goes on in the background while SpillQuill is open.",
                systemImage: "arrow.down.circle.fill"
            )
            .font(.callout)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 8))
        }
        if setup.choice.ready.count > 1 {
            Picker("Start with", selection: Binding(
                get: { setup.choice.current }, set: { if let new = $0 { select(new) } }
            )) {
                ForEach(setup.choice.inOrder) { Text($0.name).tag(Optional($0)) }
            }
            .fixedSize()
        }
        AccuracyNote()
        ErrorText(message: flow.showsServiceMessage ? "Set up at least one, or choose “Set Up Later”." : nil)
    }
}

private struct ParakeetRow: View {
    let model: ParakeetModel

    var body: some View {
        Row(
            symbolName: "laptopcomputer", title: "On this Mac",
            note: "Parakeet. Free, private and works offline. \(Vendor.parakeet.accuracyText)."
        ) {
            switch model.status {
            case .off, .failed:
                Button("Download \(ParakeetModel.size.formatted(.byteCount(style: .file)))") { model.turnOn() }
            case .downloading, .preparing:
                ParakeetProgress(status: model.status)
                Button("Cancel") { model.cancel() }
            case .ready:
                DoneLabel(text: "Ready")
            }
        }
        if case .failed(let message) = model.status { ErrorText(message: message) }
    }
}

private struct ParakeetProgress: View {
    let status: ParakeetModel.Status

    var body: some View {
        switch status {
        case .downloading(let fraction):
            let part = min(max(fraction, 0), 1)
            ProgressView(value: part) {
                Text("Downloading, \(part.formatted(.percent.precision(.fractionLength(0))))").monospacedDigit()
            }
            .frame(width: 130)
        case .preparing:
            ProgressView("Preparing…").controlSize(.small)
        default:
            EmptyView()
        }
    }
}

private struct OnlineRow: View {
    let setup: VendorSetup
    @Bindable var apiKey: APIKeyModel

    var body: some View {
        let vendor = apiKey.vendor
        let isReady = setup.choice.ready.contains(vendor), isOpen = setup.open.contains(vendor)
        Row(symbolName: "cloud", title: vendor.name, note: "\(vendor.accuracyText). With your own key.") {
            if isReady {
                DoneLabel(text: "Ready")
            } else {
                Button(isOpen ? "Close" : "Add Key…") {
                    if isOpen { setup.open.remove(vendor) } else { setup.open = [vendor] }
                }
            }
        }
        if isOpen, !isReady {
            VStack(alignment: .leading, spacing: 10) {
                APIKeyFields(apiKey: apiKey, submit: allow)
                NoteText(vendor.note)
                NoteText(vendor.sendingNotice + " The key stays in this Mac’s Keychain.")
                HStack {
                    Link("Get a key from \(vendor.name)", destination: vendor.keyPage)
                    Spacer()
                    // The text above says what the user agrees to.
                    Button("Allow and Test", action: allow).disabled(!apiKey.canSave)
                }
                APIKeyStatus(status: apiKey.status)
            }
            .padding(.leading, 36)
        }
    }

    private func allow() {
        Task { await apiKey.testAndSave() }
    }
}

// MARK: - What macOS has to allow

/// Red, because SpillQuill does not work as it should without it.
private struct MissingPermission: View {
    let permission: SystemStatus.Permission
    let system: SystemStatus
    /// In the last step, where dictating is what the user is about to do.
    var blocksTrial = false
    let fix: @MainActor (Problem.Remedy) -> Void

    var body: some View {
        let isMicrophone = permission == .microphone
        HStack(spacing: 12) {
            Image(systemName: isMicrophone ? "mic.slash.fill" : "accessibility")
                .font(.title2).foregroundStyle(.red).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .fontWeight(.semibold).foregroundStyle(.red)
                Text(note)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Allow…") {
                if isMicrophone { system.allowMicrophone(fix: fix) } else { fix(.accessibilityPermission) }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .accessibilityLabel(isMicrophone ? "Allow Microphone" : "Allow Accessibility")
        }
        .padding(12)
        .background(.red.opacity(0.1), in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.red, lineWidth: 1.5) }
    }

    private var title: String {
        if blocksTrial { return "You can’t dictate yet" }
        return permission == .microphone ? "Microphone is not allowed" : "Accessibility is not allowed"
    }

    private var note: String {
        if blocksTrial { return "SpillQuill isn’t allowed to use the microphone." }
        return permission == .microphone
            ? "Without it, SpillQuill can’t hear you. It records only while you dictate."
            : "Without it, the Globe key doesn’t work and you paste each text yourself."
    }
}

private struct PermissionsStep: View {
    let system: SystemStatus
    let microphone: MicrophoneChoice
    let check: MicrophoneCheck
    let fix: @MainActor (Problem.Remedy) -> Void

    var body: some View {
        let missing = system.missing
        if missing.isEmpty {
            StepTitle(title: "Choose your microphone", text: "Say something: the bar should move.")
        } else {
            StepTitle(
                title: missing.count == 1 ? "SpillQuill needs one permission" : "SpillQuill needs two permissions",
                text: missing.count == 1 ? "macOS asks you to confirm it." : "macOS asks you to confirm each one."
            )
            VStack(spacing: 10) {
                ForEach(missing, id: \.self) { MissingPermission(permission: $0, system: system, fix: fix) }
            }
            // The user gives them in System Settings, so look whether that has happened.
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    system.refresh()
                }
            }
        }
        if system.microphone == .allowed {
            Rows {
                Row(symbolName: "mic", title: "Microphone", note: "Only for SpillQuill.") {
                    MicrophonePicker(microphone: microphone) { Text("Microphone") }.labelsHidden().fixedSize()
                }
                Divider()
                Row(symbolName: "waveform", title: "Input level", note: "Only a check. Nothing is saved.") {
                    LevelBar(check: check)
                }
                ErrorText(message: check.errorMessage)
            }
            .onAppear { check.start() }
            .onDisappear { check.stop() }
            if microphone.bluetoothWarning != nil {
                BluetoothWarningText(microphone: microphone)
                    .padding(10)
                    .background(.orange.opacity(0.14), in: .rect(cornerRadius: 8))
            }
        }
        if missing.isEmpty {
            Rows {
                Row(symbolName: "mic", title: "Microphone", note: "Records only while you dictate.") {
                    DoneLabel(text: "Allowed")
                }
                if Edition.usesAccessibility {
                    Divider()
                    Row(
                        symbolName: "accessibility", title: "Accessibility",
                        note: "For the Globe key, and to type the text at your cursor."
                    ) { DoneLabel(text: "Allowed") }
                }
            }
        }
    }
}

/// A view of its own, because it changes ten times a second.
private struct LevelBar: View {
    let check: MicrophoneCheck

    var body: some View {
        Gauge(value: check.level) { Text("Input level") }
            .gaugeStyle(.accessoryLinearCapacity)
            .labelsHidden()
            .tint(.green)
            .frame(width: 180)
            .animation(.linear(duration: 0.1), value: check.level)
    }
}

// MARK: - The key

private struct KeyStep: View {
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let shortcut: GlobalShortcut
    let fix: @MainActor (Problem.Remedy) -> Void

    var body: some View {
        let usesGlobe = shortcut.chosen == .globe
        StepTitle(
            title: "Choose your dictation key",
            text: "Hold it while you speak, or press it twice to record hands-free."
        )
        if Edition.usesAccessibility {
            HStack(spacing: 12) {
                KeyCard(
                    symbolName: "globe", title: "Globe key", badge: "Recommended",
                    note: "One key, in the corner of your Mac’s keyboard.", isSelected: usesGlobe
                ) { shortcut.change(to: .globe) }
                KeyCard(
                    symbolName: "keyboard", title: "Your own shortcut", badge: nil,
                    note: "For keyboards without a Globe key, or if you prefer another one.", isSelected: !usesGlobe
                ) { if usesGlobe { shortcut.change(to: .standard) } }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        Rows {
            if usesGlobe {
                Row(
                    symbolName: "globe", title: "Keep the Globe key for SpillQuill",
                    note: "In Keyboard settings, set “Press Globe key to” to “Do Nothing”."
                ) {
                    if system.macOSUsesGlobeKey {
                        Button("Open…", action: SystemSettings.openKeyboard)
                    } else {
                        DoneLabel(text: "Done")
                    }
                }
            } else {
                Row(symbolName: "keyboard", title: "Shortcut", note: "Click it to type another one.") {
                    ShortcutButton(recorder: recorder, shortcut: shortcut)
                }
                if shortcut.waiting == nil { ErrorText(message: shortcut.errorMessage) }
            }
        }
        // Skipped in the step before.
        if usesGlobe, !system.canPaste {
            MissingPermission(permission: .accessibility, system: system, fix: fix)
        }
    }
}

private struct KeyCard: View {
    let symbolName: String
    let title: String
    let badge: String?
    let note: String
    let isSelected: Bool
    let select: @MainActor () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(title, systemImage: symbolName).fontWeight(.medium)
                    Spacer()
                    if let badge {
                        Text(badge)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.2), in: .capsule)
                    }
                }
                NoteText(note)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - The first dictation

private struct TrialStep: View {
    @Bindable var flow: SetupFlow
    let system: SystemStatus
    let shortcut: GlobalShortcut
    let fix: @MainActor (Problem.Remedy) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        let isReady = flow.vendors.choice.current != nil
        StepTitle(
            title: "Try it",
            text: isReady
                ? "Hold \(shortcut.current.textInSentence), say something, and let go: \(Edition.result)"
                : flow.hasService ? "You can dictate as soon as Parakeet is ready."
                : "You can dictate once you set up a service, here or in the settings."
        )
        if system.missing.contains(.microphone) {
            MissingPermission(permission: .microphone, system: system, blocksTrial: true, fix: fix)
        }
        if !isReady, let parakeet = flow.vendors.parakeet, parakeet.isWorking {
            ParakeetProgress(status: parakeet.status)
        }
        TextEditor(text: $flow.trialText)
            .font(.body)
            .focused($isFocused)
            .frame(height: 110)
            .padding(8)
            .background(.background, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
            .accessibilityLabel("Text field to try a dictation")
            .onAppear { isFocused = true }
        NoteText("SpillQuill stays in the menu bar, at the top of your screen.")
        LaunchAtLogin(system: system)
    }
}
