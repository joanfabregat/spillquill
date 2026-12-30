import AppKit
import Testing
import SpillQuillCore
@testable import SpillQuillMac

@MainActor
struct MenuTests {
    private let storage = TemporaryDefaults()
    private let log = EventLog()
    private let recordings = FakeRecordings()
    private let directory = TemporaryDirectory()
    private let history: HistoryStore
    private let microphones = FakeMicrophones()

    private let vendors: VendorChoice

    init() {
        history = HistoryStore(directory: directory.url)
        vendors = VendorChoice(ready: [.openAI], defaults: storage.defaults)
    }

    private final class Copied {
        var texts: [String] = []
    }

    private func makeMenu(copied: Copied = Copied()) -> (StatusMenu, DictationController) {
        let controller = DictationController(services: .init(
            recordingFormat: { .m4a }, microphone: FakeMicrophone(), recorder: FakeRecorder(), recordings: recordings,
            processor: FakeProcessor(recordings: recordings, log: log), output: FakeOutput(log: log),
            cancelKey: FakeCancelKey(), beep: {}
        ))
        let menu = StatusMenu(
            controller: controller, history: history,
            usage: UsageStore(directory: directory.url.appending(path: "usage")), recordings: recordings,
            shortcut: GlobalShortcut(defaults: storage.defaults, hotKeys: FakeHotKeys()),
            microphone: MicrophoneChoice(defaults: storage.defaults, microphones: microphones),
            vendors: vendors,
            actions: .init(
                copy: { copied.texts.append($0) }, selectVendor: { [vendors] in vendors.select($0) }, discard: { _ in }, fix: { _ in }, openWindow: {}, openSettings: {}, openAbout: {}, quit: {}
            )
        )
        menu.rebuild()
        return (menu, controller)
    }

    @Test func holdingOptionCopiesTheOriginal() throws {
        try history.add(Transcript(text: "On Wednesday.", original: "On Tuesday, no, Wednesday."))
        try history.add(Transcript(text: "Not corrected."))
        let copied = Copied()
        let (menu, _) = makeMenu(copied: copied)
        let alternates = menu.menu.items.indices.filter { menu.menu.items[$0].isAlternate }
        #expect(alternates.count == 1)
        let index = try #require(alternates.first)
        // An alternate has to follow the item it replaces.
        for item in [menu.menu.items[index - 1], menu.menu.items[index]] {
            NSApplication.shared.sendAction(try #require(item.action), to: item.target, from: item)
        }
        #expect(copied.texts == ["On Wednesday.", "On Tuesday, no, Wednesday."])
        #expect(menu.menu.items[index].keyEquivalentModifierMask == .option)
        #expect(menu.menu.items[index].title.hasPrefix("Copy Original: On"))
    }

    @Test func listsTheEnginesThatAreReady() throws {
        let (menu, _) = makeMenu()
        #expect(menu.menu.items.contains { $0.title == "Speech to Text" })
        #expect(!menu.menu.items.contains { $0.title.hasPrefix("Parakeet") })
        vendors.add(.parakeet)
        menu.rebuild()
        func item(_ name: String) throws -> NSMenuItem {
            try #require(menu.menu.items.first { $0.title.hasPrefix(name) })
        }
        #expect(try item("OpenAI").state == .on)
        #expect(try item("Parakeet").state == .off)
        let parakeet = try item("Parakeet")
        NSApplication.shared.sendAction(try #require(parakeet.action), to: parakeet.target, from: parakeet)
        menu.rebuild()
        #expect(vendors.current == .parakeet)
        #expect(try item("OpenAI").state == .off)
        #expect(try item("Parakeet").state == .on)
    }

    /// A bare percentage does not say what it counts.
    @Test func saysThatThePercentageIsTheAccuracy() throws {
        let (menu, _) = makeMenu()
        let title = try #require(menu.menu.items.first { $0.title.hasPrefix("OpenAI") }?.attributedTitle)
        #expect(title.string == "OpenAI\t\(Vendor.openAI.accuracyLabel)")
        // Smaller than the name.
        let sizes = [0, title.length - 1].map {
            (title.attribute(.font, at: $0, effectiveRange: nil) as? NSFont)?.pointSize
        }
        #expect(sizes == [NSFont.menuFont(ofSize: 0).pointSize, 10])
    }

    @Test func shortTitlesStayAsTheyAre() {
        #expect(MenuText.title(for: "Hello there") == "Hello there")
        #expect(MenuText.title(for: String(repeating: "a", count: 50)).count == 50)
    }

    @Test func longTitlesBecomeOneShortLine() {
        #expect(MenuText.title(for: "  One\n\ntwo\tthree ") == "One two three")
        let title = MenuText.title(for: String(repeating: "a", count: 51))
        #expect(title == String(repeating: "a", count: 49) + "…")
        #expect(MenuText.title(for: "abcd efgh", limit: 6) == "abcd…")
        #expect(MenuText.title(for: String(repeating: "👩‍👩‍👧", count: 60)).count == 50)
    }

    @Test func longTranscriptsStopBeforeTheirTime() {
        let long = String(repeating: "word ", count: 30)
        let fitted = StatusMenu.fitting(long, before: "18:00")
        #expect(fitted.hasSuffix("…"))
        #expect(fitted.count < long.count)
        #expect(StatusMenu.fitting("Short", before: "18:00") == "Short")
    }

    @Test func longMessagesAreWrapped() {
        #expect(MenuText.wrapped("aa bb cc", width: 5) == "aa bb\ncc")
        #expect(MenuText.wrapped("aaaaaaaa b", width: 5) == "aaaaaaaa\nb")
    }

    @Test func showsAnEmptyHistory() {
        let (menu, _) = makeMenu()
        #expect(menu.menu.items.contains { $0.title == "No transcripts yet" && !$0.isEnabled })
        #expect(!menu.menu.items.contains { $0.title.contains("Failed Recording") })
    }

    /// A shortcut shown by the menu would push the times away from the right edge.
    @Test func keepsShortcutsOnHiddenItems() throws {
        let (menu, _) = makeMenu()
        let shown = menu.menu.items.filter { !$0.isHidden }
        #expect(shown.allSatisfy { $0.keyEquivalent.isEmpty })
        #expect(shown.contains { $0.title == "Quit SpillQuill\t⌘Q" })
        let quit = try #require(menu.menu.items.first { $0.isHidden && $0.keyEquivalent == "q" })
        #expect(quit.allowsKeyEquivalentWhenHidden)
        #expect(menu.menu.items.contains { $0.isHidden && $0.keyEquivalent == "o" })
    }

    @Test func clickingATranscriptCopiesAllOfIt() throws {
        let text = String(repeating: "word ", count: 40) + "end"
        try history.add(Transcript(text: text))
        let copied = Copied()
        let (menu, _) = makeMenu(copied: copied)
        let item = try #require(menu.menu.items.first { $0.toolTip == text })
        #expect(item.title.count <= 50)
        // Sent directly, because menus need a running NSApplication to do it.
        _ = (item.target as? NSObject)?.perform(item.action)
        #expect(copied.texts == [text])
    }

    @Test func offersCancelOnlyWhileRecording() {
        let (menu, controller) = makeMenu()
        #expect(!menu.menu.items.contains { $0.title == "Cancel Recording" })
        controller.toggle()
        menu.rebuild()
        #expect(menu.menu.items.contains { $0.title == "Cancel Recording" })
        #expect(menu.menu.items.contains { $0.title == "Stop Dictation" && $0.isEnabled })
    }

    @Test func offersCancelWhileTranscribing() throws {
        let (menu, controller) = makeMenu()
        func item() -> NSMenuItem? { menu.menu.items.first { $0.title.hasPrefix("Cancel Transcription") } }
        #expect(item() == nil)
        controller.toggle()
        controller.toggle()
        menu.rebuild()
        #expect(!menu.menu.items.contains { $0.title.hasPrefix("Cancel Recording") })
        let cancel = try #require(item())
        _ = (cancel.target as? NSObject)?.perform(cancel.action)
        #expect(controller.state == .idle)
        #expect(recordings.pending.count == 1)
        menu.rebuild()
        #expect(item() == nil)
    }

    @Test func listsFailedRecordingsAmongTheTranscripts() throws {
        func date(_ minutes: Double) -> Date { Date(timeIntervalSinceNow: minutes * 60) }
        try history.add(Transcript(text: "Oldest", createdAt: date(-30)))
        try history.add(Transcript(text: "Newest", createdAt: date(-10)))
        let failed = Recording(url: URL(filePath: "/dev/null"), createdAt: date(-20))
        recordings.pending = [failed]
        let (menu, controller) = makeMenu()

        let items = menu.menu.items
        let index = try #require(items.firstIndex { $0.title.hasPrefix("Failed recording") })
        #expect(items[index - 1].title.hasPrefix("Newest\t"))
        #expect(items[index + 1].title.hasPrefix("Oldest\t"))
        let choices = try #require(items[index].submenu).items
        #expect(choices.map(\.title) == ["Retry", "Discard…"])
        #expect(choices.allSatisfy { $0.isEnabled })

        _ = (choices[0].target as? NSObject)?.perform(choices[0].action)
        #expect(controller.state == .transcribing)
    }

    @Test func showsOnlyTheFiveLatest() throws {
        func date(_ minutes: Double) -> Date { Date(timeIntervalSinceNow: -minutes * 60) }
        for minute in [2.0, 4, 6, 8] { try history.add(Transcript(text: "Said \(Int(minute))", createdAt: date(minute))) }
        recordings.pending = [1.0, 3, 5, 7].map { Recording(url: URL(filePath: "/dev/null"), createdAt: date($0)) }
        let (menu, _) = makeMenu()
        let shown = menu.menu.items.map(\.title).filter { $0.hasPrefix("Said") || $0.hasPrefix("Failed") }
        #expect(shown.map { String($0.prefix(6)) } == ["Failed", "Said 2", "Failed", "Said 4", "Failed"])
    }

    @Test(arguments: StatusIcon.allCases) func everyIconExists(icon: StatusIcon) throws {
        if icon.capsule != nil { return #expect(icon.image == nil) }
        #expect(try #require(icon.image).isTemplate)
    }

    @Test func waveformFollowsTheVoice() throws {
        var waveform = Waveform()
        func tallest(level: Double) -> Double {
            (0..<40).map { _ in
                waveform.advance(level: level, elapsed: 0.05)
                return waveform.heights.max()!
            }.suffix(20).max()!
        }
        let quiet = tallest(level: 0)
        let loud = tallest(level: 5)
        #expect(quiet < 0.25)
        #expect(loud > 0.8)
        #expect(tallest(level: 0) < 0.25)
        #expect(loud <= 1)
        #expect(!waveform.image(accessibilityDescription: "Recording").isTemplate)
    }

    @Test func waitingDotsLightUpInTurn() {
        var dots = WaitingDots()
        var brightest: [Int] = []
        for _ in 0..<24 {
            #expect(dots.brightness.allSatisfy { (0.3...1).contains($0) })
            let index = dots.brightness.indices.max { dots.brightness[$0] < dots.brightness[$1] }!
            if brightest.last != index { brightest.append(index) }
            // The loudness must make no difference: nothing is being recorded.
            dots.advance(level: 1, elapsed: 0.05)
        }
        #expect(brightest.prefix(3) == [0, 1, 2])
        #expect(StatusIcon.transcribing.capsule is WaitingDots)
        #expect(StatusIcon.recording.capsule is Waveform)
    }

    @Test func showsAndChangesTheMicrophone() throws {
        let (menu, controller) = makeMenu()
        func choices() throws -> [NSMenuItem] {
            menu.rebuild()
            let items = menu.menu.items
            let header = try #require(items.firstIndex { $0.title == "Microphone" })
            return Array(items[(header + 1)...].prefix { !$0.isSeparatorItem })
        }
        #expect(try choices().map(\.title) == ["System Default · Desk Microphone", "Desk Microphone", "Headset"])
        #expect(try choices().map(\.state) == [.on, .off, .off])

        let headset = try choices()[2]
        _ = (headset.target as? NSObject)?.perform(headset.action)
        #expect(try choices().map(\.state) == [.off, .off, .on])

        controller.toggle()
        #expect(try choices().allSatisfy { !$0.isEnabled })
        controller.cancel()

        microphones.connected = [FakeMicrophones.desk]
        #expect(try choices().map(\.state) == [.on, .off, .off])
        #expect(try choices().last?.title == "Headset is not connected")

        microphones.connected = []
        microphones.systemDefault = nil
        #expect(try choices().first?.title == "No microphone found")
    }

    @Test func loudnessIsBetweenZeroAndOne() {
        #expect(AudioRecorder.level(decibels: -160) == 0)
        #expect(AudioRecorder.level(decibels: 0) == 1)
        #expect(AudioRecorder.level(decibels: -30) > 0.5)
    }
}
