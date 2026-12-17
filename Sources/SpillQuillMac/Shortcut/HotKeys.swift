import ApplicationServices
import Carbon.HIToolbox

struct HotKeyHandlers: Sendable {
    var press: @MainActor @Sendable () -> Void
    var release: @MainActor @Sendable () -> Void = {}
    /// Another key was pressed while this one was down. Only the Globe key reports this.
    var interrupt: @MainActor @Sendable () -> Void = {}
}

@MainActor
protocol HotKeyRegistering: AnyObject {
    /// Throws `ShortcutError` if the system refuses the shortcut.
    func register(_ shortcut: Shortcut, handlers: HotKeyHandlers) throws -> UInt32
    func unregister(_ id: UInt32)
}

/// System-wide shortcuts. Ordinary ones go through Carbon, still the only public way that needs no permission.
@MainActor
final class SystemHotKeys: HotKeyRegistering {
    private static let signature: OSType = 0x5350_494C // "SPIL"

    private var hotKeys: [UInt32: (reference: EventHotKeyRef, handlers: HotKeyHandlers)] = [:]
    private var globeKey: (id: UInt32, key: GlobeKey)?
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?

    func register(_ shortcut: Shortcut, handlers: HotKeyHandlers) throws -> UInt32 {
        let id = nextID
        nextID += 1
        if shortcut == .globe {
            guard AXIsProcessTrusted() else { throw ShortcutError.needsAccessibility }
            let key = GlobeKey(handlers: handlers)
            guard globeKey == nil, key.start() else { throw ShortcutError.unavailable }
            globeKey = (id, key)
            return id
        }
        try installHandler()
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), UInt32(shortcut.modifiers.rawValue),
            EventHotKeyID(signature: Self.signature, id: id),
            GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &reference
        )
        guard status == noErr, let reference else { throw ShortcutError.unavailable }
        hotKeys[id] = (reference, handlers)
        return id
    }

    func unregister(_ id: UInt32) {
        if let globeKey, globeKey.id == id {
            globeKey.key.stop()
            self.globeKey = nil
        }
        guard let hotKey = hotKeys.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(hotKey.reference)
    }

    private func installHandler() throws {
        guard handler == nil else { return }
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        // The unretained pointer is safe: this object lives as long as the app.
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            guard status == noErr else { return status }
            let number = id.id
            let isPress = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let address = UInt(bitPattern: context)
            // Carbon delivers these events on the main thread.
            return MainActor.assumeIsolated {
                guard let pointer = UnsafeRawPointer(bitPattern: address) else { return OSStatus(eventNotHandledErr) }
                let hotKeys = Unmanaged<SystemHotKeys>.fromOpaque(pointer).takeUnretainedValue()
                guard let hotKey = hotKeys.hotKeys[number] else { return OSStatus(eventNotHandledErr) }
                if isPress { hotKey.handlers.press() } else { hotKey.handlers.release() }
                return noErr
            }
        }, events.count, events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { throw ShortcutError.unavailable }
    }
}

@MainActor
final class EscapeKey: CancelKey {
    private let hotKeys: any HotKeyRegistering
    private var id: UInt32?

    init(hotKeys: any HotKeyRegistering) {
        self.hotKeys = hotKeys
    }

    /// If another app owns Escape, "Cancel Recording" in the menu still works.
    func arm(_ action: @escaping @MainActor @Sendable () -> Void) {
        disarm()
        id = try? hotKeys.register(.escape, handlers: HotKeyHandlers(press: action))
    }

    func disarm() {
        if let id { hotKeys.unregister(id) }
        id = nil
    }
}
