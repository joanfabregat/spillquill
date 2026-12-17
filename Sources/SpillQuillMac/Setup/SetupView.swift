import SwiftUI
import SpillQuillCore

struct SetupView: View {
    let flow: SetupFlow
    let system: SystemStatus
    let recorder: ShortcutRecorder
    let shortcut: GlobalShortcut
    let launches: LaunchCounter
    let selectVendor: @MainActor (Vendor) -> Void
    let fix: @MainActor (Problem.Remedy) -> Void
    let finish: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            switch flow.step {
            case .services: ServicesStep(flow: flow, select: selectVendor)
            case .key: KeyStep(system: system, recorder: recorder, shortcut: shortcut, fix: fix)
            case .trial: TrialStep(flow: flow, system: system, shortcut: shortcut, launches: launches)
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
            if flow.step == .trial {
                Button("Start Dictating", action: finish).buttonStyle(.borderedProminent)
            } else {
                // Not the default button: Return belongs to the key field.
                Button("Continue") { flow.goOn() }.buttonStyle(.borderedProminent)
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

// MARK: - The key and the permissions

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
            Divider()
            Row(symbolName: "mic", title: "Microphone", note: "Records only while you dictate.") {
                PermissionButton(name: "Microphone", isAllowed: system.microphone == .allowed) {
                    system.allowMicrophone(fix: fix)
                }
            }
            if Edition.usesAccessibility {
                Divider()
                Row(
                    symbolName: "accessibility", title: "Accessibility",
                    note: usesGlobe ? "For the Globe key, and to type the text at your cursor."
                        : "Types the text at your cursor. Without it, you paste with Command-V."
                ) {
                    PermissionButton(name: "Accessibility", isAllowed: system.canPaste) {
                        fix(.accessibilityPermission)
                    }
                }
            }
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
    let launches: LaunchCounter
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
        VStack(alignment: .leading, spacing: 6) {
            LaunchAtLogin(system: system)
            LaunchCountToggle(launches: launches)
        }
    }
}
