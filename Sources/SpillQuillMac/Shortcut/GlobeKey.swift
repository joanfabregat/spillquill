import Carbon.HIToolbox
import CoreGraphics
import Foundation

#if FullEdition
/// Watches the Globe (fn) key, which the ordinary shortcut system cannot register.
///
/// This needs the Accessibility permission. It only looks at whether the Globe key is down and whether some
/// other key was pressed meanwhile. It never looks at which key that was, beyond telling Globe apart, and keeps nothing.
final class GlobeKey: @unchecked Sendable {
    private static let emojiKey: Int64 = 179

    private let handlers: HotKeyHandlers
    // Both are set before the event thread starts handling events and never change after that.
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    // Only used on the event thread.
    private var isDown = false

    /// macOS calls this on the event thread. It must stay outside `start()`: Swift would take a closure written
    /// there for main actor code, and stop the app at the first key press.
    static let callback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let key = Unmanaged<GlobeKey>.fromOpaque(context).takeUnretainedValue()
        return key.shouldPass(type, event) ? Unmanaged.passUnretained(event) : nil
    }

    init(handlers: HotKeyHandlers) {
        self.handlers = handlers
    }

    /// Returns false if macOS does not allow it.
    @MainActor
    func start() -> Bool {
        // The first place is as early as macOS allows, before it decides to open the emoji picker itself.
        tap = makeTap(at: .cghidEventTap) ?? makeTap(at: .cgSessionEventTap)
        guard tap != nil else { return false }

        // Every key press in every app waits for this callback, so it must not share the main thread,
        // which can be busy or blocked by a system question.
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            guard let tap else { return }
            runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Globe key"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    @MainActor
    private func makeTap(at location: CGEventTapLocation) -> CFMachPort? {
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp]
        return CGEvent.tapCreate(
            tap: location, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: types.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) },
            callback: Self.callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
    }

    /// Must be called before letting go of this object.
    @MainActor
    func stop() {
        guard let tap, let runLoop else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        CFRunLoopStop(runLoop)
    }

    private func shouldPass(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // The release may have been missed. Not knowing must never leave the microphone on.
            if isDown {
                isDown = false
                send(handlers.release)
            }
            return true
        case .flagsChanged where code == Int64(kVK_Function):
            let down = event.flags.contains(.maskSecondaryFn)
            guard down != isDown else { return true }
            isDown = down
            send(down ? handlers.press : handlers.release)
            // Not passed on, so that macOS does not also open the emoji picker or change the input source.
            return false
        // Some keyboards also send this after a short press of the Globe key. It opens the emoji picker.
        case .keyDown where code == Self.emojiKey, .keyUp where code == Self.emojiKey:
            return false
        case .keyDown where isDown:
            send(handlers.interrupt)
            return true
        default:
            return true
        }
    }

    private func send(_ handler: @escaping @MainActor @Sendable () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated(handler) }
    }
}
#endif

/// What macOS itself does with the Globe key.
enum GlobeKeySetting {
    /// False when the user chose "Do Nothing" in Keyboard settings.
    static var isUsedByMacOS: Bool {
        UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int != 0
    }
}
