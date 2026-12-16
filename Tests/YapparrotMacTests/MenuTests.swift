import AppKit
import Testing
import YapparrotCore
@testable import YapparrotMac

@MainActor
struct MenuTests {
    private let storage = TemporaryDefaults()
    private let log = EventLog()
    private let recordings = FakeRecordings()
    private let directory = TemporaryDirectory()
    private let history: HistoryStore

    init() { history = HistoryStore(directory: directory.url) }

    private final class Copied {
        var texts: [String] = []
    }

    private func makeMenu(copied: Copied = Copied()) -> (StatusMenu, DictationController) {
        let controller = DictationController(services: .init(
            hasAPIKey: { true }, microphone: FakeMicrophone(), recorder: FakeRecorder(), recordings: recordings,
            processor: FakeProcessor(recordings: recordings, log: log), output: FakeOutput(log: log),
            cancelKey: FakeCancelKey(), beep: {}
        ))
        let menu = StatusMenu(
            controller: controller, history: history, recordings: recordings,
            shortcut: GlobalShortcut(defaults: storage.defaults, hotKeys: FakeHotKeys()),
            actions: .init(
                copy: { copied.texts.append($0) }, discard: { _ in }, fix: { _ in }, openSettings: {}, quit: {}
            )
        )
        menu.rebuild()
        return (menu, controller)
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

    @Test func longMessagesAreWrapped() {
        #expect(MenuText.wrapped("aa bb cc", width: 5) == "aa bb\ncc")
        #expect(MenuText.wrapped("aaaaaaaa b", width: 5) == "aaaaaaaa\nb")
    }

    @Test func showsAnEmptyHistory() {
        let (menu, _) = makeMenu()
        #expect(menu.menu.items.contains { $0.title == "No transcripts yet" && !$0.isEnabled })
        #expect(!menu.menu.items.contains { $0.title.contains("Failed Recording") })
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

    @Test func offersRetryForFailedRecordings() {
        recordings.pending = [Recording(url: URL(filePath: "/dev/null"))]
        let (menu, _) = makeMenu()
        #expect(menu.menu.items.contains { $0.title == "Retry Failed Recording" && $0.isEnabled })
        #expect(menu.menu.items.contains { $0.title == "Discard Failed Recording…" && $0.isEnabled })
    }

    @Test(arguments: StatusIcon.allCases) func everyIconExists(icon: StatusIcon) throws {
        let image = try #require(icon.image)
        #expect(image.isTemplate == (icon != .recording))
    }
}
