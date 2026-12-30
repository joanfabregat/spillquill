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
        var openSettings: @MainActor () -> Void
        var openAbout: @MainActor () -> Void
        var quit: @MainActor () -> Void
    }

    let menu = NSMenu()

    private let controller: DictationController
    private let history: HistoryStore
    private let usage: UsageStore
    private let recordings: any RecordingLibrary
    private let shortcut: GlobalShortcut
    private let microphone: MicrophoneChoice
    private let vendors: VendorChoice
    private let fallback: ParakeetFallback?
    private let updates: Updates?
    private let actions: Actions
    private var isOpen = false

    init(
        controller: DictationController, history: HistoryStore, usage: UsageStore, recordings: any RecordingLibrary,
        shortcut: GlobalShortcut, microphone: MicrophoneChoice, vendors: VendorChoice,
        fallback: ParakeetFallback? = nil, updates: Updates? = nil, actions: Actions
    ) {
        self.controller = controller
        self.history = history
        self.usage = usage
        self.recordings = recordings
        self.shortcut = shortcut
        self.microphone = microphone
        self.vendors = vendors
        self.fallback = fallback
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
        trailingTab = MenuPanels.trailingTab(withSubmenus: entries.contains { if case .failed = $0 { true } else { false } })
        addHeader()
        addUpdate()
        addToday()
        addTranscripts()
        addVendors()
        addMicrophones()
        menu.addItem(.separator())
        // The icons go in the check mark column, so that the titles stay lined up with the others.
        addWithShortcut("Open SpillQuill…", key: "o", shown: "⌘O") { [actions] in actions.openWindow() }
            .offStateImage = MenuPanels.mark("macwindow")
        addWithShortcut("Settings…", key: ",", shown: "⌘,") { [actions] in actions.openSettings() }
            .offStateImage = MenuPanels.mark("gearshape")
        add("About SpillQuill") { [actions] in actions.openAbout() }.offStateImage = MenuPanels.mark("info.circle")
        addWithShortcut("Quit SpillQuill", key: "q", shown: "⌘Q") { [actions] in actions.quit() }
            .offStateImage = MenuPanels.mark("power")
    }

    // MARK: - Sections

    /// Only in the edition from GitHub, once a new version was found.
    static func updateTitle(_ updates: Updates?) -> String? {
        guard let updates, let version = updates.available else { return nil }
        return updates.isDownloaded ? "Restart to Update to \(version)" : "Update to \(version)…"
    }

    /// Under the header, so that it is the first thing seen. Not while dictating, which needs the menu clear.
    private func addUpdate() {
        guard controller.state == .idle, let updates, let title = Self.updateTitle(updates) else { return }
        let banner = UpdateBanner(
            title: title, detail: "Restarts SpillQuill when you're not dictating",
            isEnabled: updates.status != .checking
        ) { [menu] in
            menu.cancelTracking()
            updates.install()
        }
        menu.addItem(MenuPanels.item(banner, title: title))
    }

    /// What the header says, from the state of the dictation.
    var header: (badge: MenuHeader.Badge, hint: String) {
        let keys = shortcut.current.textInSentence
        return switch controller.state {
        case .idle: (
                controller.problem != nil ? .problem : isOffline ? .offline : .ready,
                "Hold \(keys) to dictate · press twice for hands-free"
            )
        case .askingPermission: (.waiting, "Waiting for microphone permission…")
        case .recording: (.recording, "Press \(keys) again to stop, or Escape to cancel.")
        case .transcribing: (.transcribing, "Your text is on its way. Press Escape to cancel.")
        case .correcting: (.correcting, "Improving your text. Press Escape to use the original.")
        }
    }

    private func addHeader() {
        let (badge, hint) = header
        menu.addItem(MenuPanels.item(MenuHeader(badge: badge, hint: hint)))
        if isOffline, let vendor = fallback?.replaceable {
            addText("No connection: Parakeet transcribes on this Mac until \(vendor.name) is reachable again.")
        }
        if controller.state == .recording {
            add("Stop Dictation") { [controller] in controller.toggle() }
            addWithShortcut("Cancel Recording", key: "\u{1B}", modifiers: [], shown: "esc") { [controller] in
                controller.cancel()
            }
        }
        if controller.state == .transcribing {
            addWithShortcut("Cancel Transcription", key: "\u{1B}", modifiers: [], shown: "esc") { [controller] in
                controller.cancelTranscription()
            }
            .toolTip = "Keeps the recording, so that you can retry it"
        }
        if controller.state == .correcting {
            addWithShortcut("Use Original", key: "\u{1B}", modifiers: [], shown: "esc") { [controller] in
                controller.useOriginal()
            }
        }
        if let notice = controller.notice { addText(notice) }
        if let problem = controller.problem {
            addText(problem.message)
            if let remedy = problem.remedy {
                add("\(remedy.buttonTitle)…") { [actions] in actions.fix(remedy) }
            }
        }
    }

    /// Parakeet stands in for the chosen vendor until the connection is back.
    private var isOffline: Bool { fallback?.isActive == true }

    private func addToday() {
        let today = UsageReport(usage.entries, period: .today)
        menu.addItem(.separator())
        menu.addItem(MenuPanels.item(TodayCard(
            words: today.words,
            week: UsageReport(usage.entries, period: .week).bars,
            speaking: UsageReport.duration(today.seconds),
            saved: UsageReport.duration(today.secondsSaved)
        )))
    }
    /// The check mark says which microphone is used, a click changes it.
    private func addMicrophones() {
        menu.addItem(.separator())
        menu.addItem(MenuPanels.section("Microphone", symbol: "mic.fill", color: .red))
        let connected = microphone.connected
        if connected.isEmpty, microphone.systemDefault == nil { return addText("No microphone found") }
        addMicrophone("System Default", detail: microphone.systemDefault?.name, nil)
        for connected in connected { addMicrophone(connected.name, connected) }
        // The selection is kept for when it comes back. Until then the default is used, so that has the check mark.
        if let selected = microphone.selected, microphone.connectedSelection == nil {
            addText("\(selected.name) is not connected")
        }
    }

    private func addMicrophone(_ name: String, detail: String? = nil, _ choice: Microphone?) {
        // A recording cannot change microphones halfway.
        let item = add(MenuText.title(for: name), isEnabled: controller.state != .recording) { [microphone] in
            microphone.select(choice)
        }
        if let detail { item.attributedTitle = Self.title(name, detail: detail, tab: trailingTab) }
        item.state = microphone.connectedSelection?.id == choice?.id ? .on : .off
    }

    /// The engines that are set up, with how accurate each one was in our test.
    private func addVendors() {
        guard !vendors.ready.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(MenuPanels.section("Speech to Text", symbol: "waveform", color: .purple))
        // In the same order as on the Speech to Text page.
        for vendor in Vendor.byAccuracy(vendors.inOrder) {
            // A recording that was already sent cannot change vendors.
            let item = add(vendor.name, isEnabled: controller.state != .transcribing && controller.state != .correcting) { [actions] in
                actions.selectVendor(vendor)
            }
            if vendor.measuredAccuracy != nil {
                // While offline, Parakeet transcribes, but the check mark stays on the chosen vendor.
                let parakeetDetail = isOffline ? "in use now" : "on this Mac"
                item.attributedTitle = Self.title(
                    vendor.name, detail: vendor == .parakeet ? parakeetDetail : nil,
                    // Small, as a side note to the name.
                    trailing: vendor.accuracyLabel, trailingFont: .menuFont(ofSize: 10), tab: trailingTab
                )
            }
            item.toolTip = "\(vendor.modelName), \(vendor.accuracyLabel) in our test"
            item.state = vendor == vendors.current ? .on : .off
        }
    }

    private func addTranscripts() {
        menu.addItem(.separator())
        menu.addItem(MenuPanels.section("Recent Transcripts · click to copy", symbol: "text.bubble.fill", color: .blue))
        let entries = self.entries
        if entries.isEmpty { return addText("No transcripts yet") }
        for entry in entries {
            switch entry {
            case .transcript(let transcript): addTranscript(transcript)
            case .failed(let recording): addFailed(recording)
            }
        }
    }

    private var entries: ArraySlice<TranscriptEntry> {
        TranscriptEntry.list(history.transcripts, failed: recordings.pending).prefix(TranscriptEntry.menuLimit)
    }

    private func addTranscript(_ transcript: Transcript) {
        let time = Self.time(transcript.createdAt)
        let title = Self.fitting(MenuText.title(for: transcript.text), before: time, tab: trailingTab)
        let item = add(title) { [actions] in actions.copy(transcript.text) }
        item.attributedTitle = Self.title(title, trailing: time, tab: trailingTab)
        item.toolTip = transcript.text
        item.setAccessibilityHelp("Copies the full transcript")
        guard let original = transcript.original else { return }
        // Takes the place of the other one while Option is held.
        let alternateTitle = Self.fitting(MenuText.title(for: "Copy Original: \(original)"), before: time, tab: trailingTab)
        let alternate = add(alternateTitle, modifiers: .option) { [actions] in actions.copy(original) }
        alternate.attributedTitle = Self.title(alternateTitle, trailing: time, tab: trailingTab)
        alternate.toolTip = original
        alternate.setAccessibilityHelp("Copies the text before it was corrected")
        alternate.isAlternate = true
    }

    private func addFailed(_ recording: Recording) {
        let time = Self.time(recording.createdAt)
        let item = NSMenuItem(title: "Failed recording, \(time)", action: nil, keyEquivalent: "")
        item.offStateImage = MenuPanels.mark("exclamationmark.triangle")
        let isIdle = controller.state == .idle
        let choices = NSMenu()
        choices.autoenablesItems = false
        add("Retry", to: choices, isEnabled: isIdle) { [controller] in controller.retry(recording) }
        add("Discard…", to: choices, isEnabled: isIdle) { [actions] in actions.discard(recording) }
        item.submenu = choices
        menu.addItem(item)
    }

    // MARK: - Items

    private static func time(_ date: Date) -> String {
        date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
    }

    /// A gray detail after the title, and gray text lined up on the right edge of the menu, in `trailingFont` if given.
    private static func title(
        _ title: String, detail: String? = nil, trailing: String? = nil, trailingFont: NSFont? = nil, tab: Double
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: tab)]
        let plain: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: style]
        var gray = plain
        gray[.foregroundColor] = NSColor.secondaryLabelColor
        let text = NSMutableAttributedString(string: title, attributes: plain)
        if let detail { text.append(NSAttributedString(string: " · \(detail)", attributes: gray)) }
        if let trailingFont { gray[.font] = trailingFont }
        if let trailing { text.append(NSAttributedString(string: "\t\(trailing)", attributes: gray)) }
        return text
    }

    private static var font: NSFont { .menuFont(ofSize: 0) }

    /// Shortens the title until it ends well before the figure on its right.
    static func fitting(_ title: String, before trailing: String, tab: Double = MenuPanels.trailingTab()) -> String {
        let room = tab - width(trailing) - 16
        guard width(title) > room else { return title }
        var kept = Substring(title)
        while !kept.isEmpty, width(kept.trimmingCharacters(in: .whitespaces) + "…") > room { kept = kept.dropLast() }
        return kept.trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func width(_ text: String) -> Double {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private func addText(_ text: String) {
        let item = NSMenuItem()
        // Only an attributed title can have several lines.
        item.attributedTitle = NSAttributedString(
            string: MenuText.wrapped(text), attributes: [.font: NSFont.menuFont(ofSize: 0)]
        )
        item.isEnabled = false
        menu.addItem(item)
    }

    /// Where the figures on the right end. Set on each rebuild, as it depends on whether a submenu is shown.
    private var trailingTab = MenuPanels.trailingTab()

    /// The shortcut is written as gray text on the right, like the times, and works through a hidden item: a menu
    /// that shows a shortcut keeps a column for it, which would push the times away from the right edge.
    @discardableResult
    private func addWithShortcut(
        _ title: String, key: String, modifiers: NSEvent.ModifierFlags = .command, shown: String,
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = add(title, action: action)
        item.attributedTitle = Self.title(title, trailing: shown, tab: trailingTab)
        let hidden = add(title, key: key, modifiers: modifiers, action: action)
        hidden.isHidden = true
        hidden.allowsKeyEquivalentWhenHidden = true
        return item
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
