import AppKit
import YapparrotCore

/// Fills the menu from the current state each time it opens or something changes while it is open.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    struct Actions {
        var copy: @MainActor (String) -> Void
        var discard: @MainActor (Recording) -> Void
        var fix: @MainActor (Problem.Remedy) -> Void
        var openSettings: @MainActor () -> Void
        var quit: @MainActor () -> Void
    }

    let menu = NSMenu()

    private let controller: DictationController
    private let history: HistoryStore
    private let recordings: any RecordingLibrary
    private let shortcut: GlobalShortcut
    private let actions: Actions
    private var isOpen = false

    init(
        controller: DictationController, history: HistoryStore, recordings: any RecordingLibrary,
        shortcut: GlobalShortcut, actions: Actions
    ) {
        self.controller = controller
        self.history = history
        self.recordings = recordings
        self.shortcut = shortcut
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
        addFailedRecording()
        menu.addItem(.separator())
        addTranscripts()
        menu.addItem(.separator())
        add("Settings…", key: ",", modifiers: .command) { [actions] in actions.openSettings() }
        add("Quit Yapparrot", key: "q", modifiers: .command) { [actions] in actions.quit() }
    }

    // MARK: - Sections

    private func addStatus() {
        let keys = shortcut.current.displayText
        let status = switch controller.state {
        case .idle: "Ready. Press \(keys) to dictate."
        case .askingPermission: "Waiting for microphone permission…"
        case .recording: "Recording. Press \(keys) to stop."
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
            key: shortcut.current.menuKeyEquivalent, modifiers: shortcut.current.modifierFlags,
            isEnabled: isRecording || controller.state == .idle
        ) { [controller] in controller.toggle() }
        if isRecording {
            add("Cancel Recording", key: "\u{1B}") { [controller] in controller.cancel() }
        }
    }

    /// One recording at a time, newest first. Retrying all of them at once could push
    /// transcripts out of the short history before the user has seen them.
    private func addFailedRecording() {
        guard let recording = recordings.pending.first else { return }
        menu.addItem(.separator())
        let count = recordings.pending.count
        let time = recording.createdAt.formatted(date: .abbreviated, time: .shortened)
        addText(count == 1 ? "Not transcribed yet: \(time)" : "\(count) not transcribed yet, newest: \(time)")
        let isIdle = controller.state == .idle
        add("Retry Failed Recording", isEnabled: isIdle) { [controller] in controller.retry() }
        add("Discard Failed Recording…", isEnabled: isIdle) { [actions] in actions.discard(recording) }
    }

    private func addTranscripts() {
        menu.addItem(.sectionHeader(title: "Recent Transcripts"))
        if history.transcripts.isEmpty { return addText("No transcripts yet") }
        for transcript in history.transcripts.prefix(HistoryStore.limit) {
            let item = add(MenuText.title(for: transcript.text)) { [actions] in actions.copy(transcript.text) }
            item.toolTip = transcript.text
            item.setAccessibilityHelp("Copies the full transcript")
        }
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
        _ title: String, key: String = "", modifiers: NSEvent.ModifierFlags = [], isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = ActionMenuItem(title: title, key: key, action: action)
        item.keyEquivalentModifierMask = modifiers
        item.isEnabled = isEnabled
        menu.addItem(item)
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
