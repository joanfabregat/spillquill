#if FullEdition
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Testing
@testable import SpillQuillMac

@MainActor
struct GlobeKeyTests {
    private final class Log {
        var events: [String] = []
    }

    /// macOS delivers key events on a thread of their own, never on the main one.
    @Test func handlesKeysOutsideTheMainThread() async {
        let log = Log()
        let key = GlobeKey(handlers: HotKeyHandlers(
            press: { log.events.append("press") },
            release: { log.events.append("release") },
            interrupt: { log.events.append("interrupt") }
        ))
        let passed = await withCheckedContinuation { (continuation: CheckedContinuation<[Bool], Never>) in
            Thread {
                continuation.resume(returning: [
                    Self.send(.keyDown, kVK_ANSI_A, to: key),
                    Self.send(.flagsChanged, kVK_Function, .maskSecondaryFn, to: key),
                    Self.send(.keyDown, kVK_ANSI_A, .maskSecondaryFn, to: key),
                    Self.send(.flagsChanged, kVK_Function, to: key),
                    // What opens the emoji picker on some keyboards.
                    Self.send(.keyDown, 179, to: key),
                    Self.send(.keyUp, 179, to: key),
                    Self.send(.keyUp, kVK_ANSI_A, to: key),
                ])
            }.start()
        }
        // The handlers were queued on the main thread before this.
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }

        // Only the Globe key itself is kept from the other apps.
        #expect(passed == [true, false, true, false, false, false, true])
        #expect(log.events == ["press", "interrupt", "release"])
    }

    private nonisolated static func send(
        _ type: CGEventType, _ code: Int, _ flags: CGEventFlags = [], to key: GlobeKey
    ) -> Bool {
        guard let proxy = CGEventTapProxy(bitPattern: 1),
              let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)
        else { return false }
        event.type = type
        event.flags = flags
        return GlobeKey.callback(proxy, type, event, Unmanaged.passUnretained(key).toOpaque()) != nil
    }
}
#endif
