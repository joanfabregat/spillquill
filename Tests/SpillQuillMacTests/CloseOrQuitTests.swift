import AppKit
import Testing
@testable import SpillQuillMac

@MainActor
struct CloseOrQuitTests {
    @Test func offersToCloseTheWindowFirstThenToQuit() {
        let alert = MainWindow.closeOrQuitAlert()
        #expect(alert.messageText == "Do you want to close the window or quit SpillQuill entirely?")
        #expect(alert.buttons.map(\.title) == ["Close Window", "Quit SpillQuill", "Cancel"])
        // Return closes the window, Escape keeps it open.
        #expect(alert.buttons[0].keyEquivalent == "\r")
        #expect(alert.buttons[2].keyEquivalent == "\u{1b}")
    }

    /// Command-Q has to reach the question instead of quitting right away.
    @Test func commandQAsksFirst() throws {
        let target = NSObject(), quit = Selector(("quit"))
        let menu = MainMenu.make(target: target, settings: Selector(("openSettings")), quit: quit)
        let item = try #require(menu.items.first?.submenu?.items.first { $0.keyEquivalent == "q" })
        #expect(item.action == quit)
        #expect(item.target === target)
    }
}
