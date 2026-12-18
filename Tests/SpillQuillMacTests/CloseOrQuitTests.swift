import AppKit
import Testing
@testable import SpillQuillMac

@MainActor
struct CloseOrQuitTests {
    @Test func offersToCloseTheWindowFirstThenToQuit() {
        let alert = MainWindow.closeOrQuitAlert()
        #expect(alert.messageText == "Do you want to close the window or quit SpillQuill?")
        #expect(alert.buttons.map(\.title) == ["Close Window", "Quit SpillQuill", "Cancel"])
        // Return closes the window, Escape keeps it open.
        #expect(alert.buttons[0].keyEquivalent == "\r")
        #expect(alert.buttons[2].keyEquivalent == "\u{1b}")
    }
}
