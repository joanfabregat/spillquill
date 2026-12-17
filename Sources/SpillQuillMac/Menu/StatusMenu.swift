import AppKit
import SpillQuillCore

/// Fills the menu from the current state each time it opens or something changes while it is open.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    struct Actions {
        var copy: @MainActor (String) -> Void
        var selectVendor: @MainActor (Vendor) -> Void
        var discard: @MainActor (Recording) -> Void
        var fix: @MainActor (Problem.Remedy) -> Void
        var openWindow: @MainActor () -> Void
        var quit: @MainActor () -> Void
    }

    let menu = NSMenu()

    private let controller: DictationController
    private let history: HistoryStore
    private let recordings: any RecordingLibrary
    private let shortcut: GlobalShortcut
    private let microphone: MicrophoneChoice
    private let vendors: VendorChoice
    private let updates: Updates?
    private let actions: Actions
    private var isOpen = false

    init(
        controller: DictationController, history: HistoryStore, recordings: any RecordingLibrary,
        shortcut: GlobalShortcut, microphone: MicrophoneChoice, vendors: VendorChoice, updates: Updates?,
        actions: Actions
    ) {
        self.controller = controller
        self.history = history
        self.recordings = recordings
        self.shortcut = shortcut
        self.microphone = microphone
        self.vendors = vendors
        self.updates = updates
        self.actions = actions
        super.init()
        menu.autoenablesItems = false
        menu.delegate = self
    }

    func menuNeedsUpdate(_ menu: NSMenu) { rebuild() }
    func menuWillOpen(_ menu: NSMenu) { isOpen = true }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        controller.dismissNotice()
    }

    func refreshIfOpen() {
        if isOpen { rebuild() }
    }

    func rebuild() {
        menu.removeAllItems()
        addStatus()
        menu.addItem(.separator())
        addDictation()
        menu.addItem(.separator())
        addTranscripts()
        addMicrophones()
        addVendors()
        menu.addItem(.separator())
        addUpdate()
        add("Open SpillQuill…", key: "o", modifiers: .command) { [actions] in actions.openWindow() }
        add("Quit SpillQuill", key: "q", modifiers: .command) { [actions] in actions.quit() }
    }

    // MARK: - Sections

    private func addStatus() {
        let keys = shortcut.current.textInSentence
        let status = switch controller.state {
        case .idle: "Hold \(keys) to dictate, or press it twice to keep recording."
        case .askingPermission: "Waiting for microphone permission…"
        case .recording: "Recording. Press Escape to cancel."
        case .transcribing: "Transcribing…"
        }
        addText(status)
        if let notice = controller.notice { addText(notice) }
        if let problem = controller.problem {
            menu.addItem(.separator())
            addText(problem.message)
            if let remedy = problem.remedy {
                add("\(remedy.buttonTitle)…") { [actions] in actions.fix(remedy) }
            }
        }
    }

    private func addDictation() {
        let isRecording = controller.state == .recording
        add(
            isRecording ? "Stop Dictation" : "Start Dictation",
            isEnabled: isRecording || controller.state == .idle
        ) { [controller] in controller.toggle() }
        if isRecording {
            add("Cancel Recording", key: "\u{1B}") { [controller] in controller.cancel() }
        }
    }

    /// The check mark says which microphone is used, a click changes it.
    private func addMicrophones() {
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Microphone"))
        let connected = microphone.connected
        if connected.isEmpty, microphone.systemDefault == nil { return addText("No microphone found") }
        addMicrophone("System Default" + (microphone.systemDefault.map { " (\($0.name))" } ?? ""), nil)
        for connected in connected { addMicrophone(connected.name, connected) }
        // The selection is kept for when it comes back. Until then the default is used, so that has the check mark.
        if let selected = microphone.selected, microphone.connectedSelection == nil {
            addText("\(selected.name) is not connected")
        }
    }

    private func addMicrophone(_ name: String, _ choice: Microphone?) {
        // A recording cannot change microphones halfway.
        let item = add(MenuText.title(for: name), isEnabled: controller.state != .recording) { [microphone] in
            microphone.select(choice)
        }
        item.state = microphone.connectedSelection?.id == choice?.id ? .on : .off
    }

    /// Only when there is something to choose.
    private func addVendors() {
        guard vendors.ready.count > 1 else { return }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Transcribe With"))
        for vendor in vendors.inOrder {
            // A recording that was already sent cannot change vendors.
            let item = add(
                "\(vendor.name) (\(vendor.modelName))", isEnabled: controller.state != .transcribing
            ) { [actions] in actions.selectVendor(vendor) }
            item.state = vendor == vendors.current ? .on : .off
        }
    }

    private func addTranscripts() {
        menu.addItem(.sectionHeader(title: "Recent Transcripts"))
        let entries = TranscriptEntry.list(history.transcripts, failed: recordings.pending).prefix(TranscriptEntry.menuLimit)
        if entries.isEmpty { return addText("No transcripts yet") }
        for entry in entries {
            switch entry {
            case .transcript(let transcript): addTranscript(transcript)
            case .failed(let recording): addFailed(recording)
            }
        }
    }

    private func addTranscript(_ transcript: Transcript) {
        let item = add(MenuText.title(for: transcript.text)) { [actions] in actions.copy(transcript.text) }
        item.toolTip = transcript.text
        item.setAccessibilityHelp("Copies the full transcript")
    }

    private func addFailed(_ recording: Recording) {
        let time = recording.createdAt.formatted(
            date: Calendar.current.isDateInToday(recording.createdAt) ? .omitted : .abbreviated, time: .shortened
        )
        let item = NSMenuItem(title: "Failed recording, \(time)", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Failed")
        let isIdle = controller.state == .idle
        let choices = NSMenu()
        choices.autoenablesItems = false
        add("Retry", to: choices, isEnabled: isIdle) { [controller] in controller.retry(recording) }
        add("Discard…", to: choices, isEnabled: isIdle) { [actions] in actions.discard(recording) }
        item.submenu = choices
        menu.addItem(item)
    }

    private func addUpdate() {
        guard let updates, let version = updates.available else { return }
        add("Update to \(version)…", isEnabled: updates.status != .checking) { updates.install() }
    }

    // MARK: - Items

    private func addText(_ text: String) {
        let item = NSMenuItem()
        // Only an attributed title can have several lines.
        item.attributedTitle = NSAttributedString(
            string: MenuText.wrapped(text), attributes: [.font: NSFont.menuFont(ofSize: 0)]
        )
        item.isEnabled = false
        menu.addItem(item)
    }

    @discardableResult
    private func add(
        _ title: String, to menu: NSMenu? = nil, key: String = "", modifiers: NSEvent.ModifierFlags = [], isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = ActionMenuItem(title: title, key: key, action: action)
        item.keyEquivalentModifierMask = modifiers
        item.isEnabled = isEnabled
        (menu ?? self.menu).addItem(item)
        return item
    }
}

private final class ActionMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, key: String, action: @escaping @MainActor () -> Void) {
        handler = action
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Not used") }

    @MainActor @objc private func run() { handler() }
}
