import Foundation
import Testing
@testable import SpillQuillMac

@MainActor
struct CursorBubbleTests {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let size = CursorBubble.size

    private func frame(near cursor: CGRect?) -> CGRect {
        CGRect(origin: CursorBubble.origin(near: cursor, in: area), size: size)
    }

    @Test func sitsJustBelowTheCursor() {
        let cursor = CGRect(x: 500, y: 400, width: 0, height: 18)
        let frame = frame(near: cursor)
        #expect(frame.maxY < cursor.minY && frame.maxY > cursor.minY - 10)
        #expect(frame.midX == 500)
    }

    @Test func movesAboveACursorAtTheBottom() {
        let cursor = CGRect(x: 500, y: 10, width: 0, height: 18)
        #expect(frame(near: cursor).minY > cursor.maxY)
    }

    @Test(arguments: [0.0, 1000.0]) func staysOnTheScreen(x: Double) {
        #expect(area.contains(frame(near: CGRect(x: x, y: 400, width: 0, height: 18))))
    }

    @Test func goesToTheBottomWhenTheCursorIsUnknown() {
        let frame = frame(near: nil)
        #expect(frame.midX == area.midX && frame.maxY < 100)
        #expect(area.contains(frame))
    }

    #if FullEdition
    @Test func ignoresPositionsThatCannotBeRight() {
        #expect(TextCursor.isPlausible(CGRect(x: 10, y: 10, width: 0, height: 16)))
        #expect(!TextCursor.isPlausible(.zero))
        #expect(!TextCursor.isPlausible(CGRect(x: 0, y: 0, width: 900, height: 900)))
        #expect(!TextCursor.isPlausible(.null))
    }

    /// Ten points per character and line, the way Apple's text views answer.
    private func cursor(in text: String, at location: Int) -> CGRect? {
        let characters = Array(text)
        return TextCursor.cursor(at: location, fieldFrame: CGRect(x: 2, y: 0, width: 500, height: 200)) { start, length in
            let before = characters.prefix(start).split(separator: "\n", omittingEmptySubsequences: false)
            let line = Double(before.count - 1), column = Double(before.last?.count ?? 0)
            if length == 0 { return CGRect(x: 2 + column * 10, y: line * 10 - 10, width: 0, height: 10) }
            guard start < characters.count else { return nil }
            let isLineBreak = characters[start] == "\n"
            if isLineBreak, start == characters.count - 1 { return nil }
            return CGRect(x: 2 + column * 10, y: line * 10, width: isLineBreak ? 400 : 10, height: 10)
        }
    }

    @Test(arguments: [
        ("abc\nde", 0, 2.0, 0.0), ("abc\nde", 3, 32, 0), ("abc\nde", 4, 2, 10), ("abc\nde", 6, 22, 10),
        ("abc\n", 4, 2, 10), ("abc\n\n", 5, 2, 20), ("", 0, 2, 0),
    ])
    func findsTheCursorFromItsNeighbors(text: String, location: Int, x: Double, y: Double) {
        #expect(cursor(in: text, at: location) == CGRect(x: x, y: y, width: 0, height: 10))
    }
    #endif
}
