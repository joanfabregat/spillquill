import Carbon.HIToolbox

@MainActor
protocol HotKeyRegistering: AnyObject {
    /// Throws `ShortcutError.unavailable` if the system refuses the shortcut.
    func register(_ shortcut: Shortcut, action: @escaping @MainActor () -> Void) throws -> UInt32
    func unregister(_ id: UInt32)
}

/// System-wide shortcuts through Carbon, which is still the only public way that needs no permission.
@MainActor
final class CarbonHotKeys: HotKeyRegistering {
    private static let signature: OSType = 0x5941_5050 // "YAPP"

    private var hotKeys: [UInt32: (reference: EventHotKeyRef, action: @MainActor () -> Void)] = [:]
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?

    func register(_ shortcut: Shortcut, action: @escaping @MainActor () -> Void) throws -> UInt32 {
        try installHandler()
        let id = nextID
        nextID += 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), UInt32(shortcut.modifiers.rawValue),
            EventHotKeyID(signature: Self.signature, id: id),
            GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &reference
        )
        guard status == noErr, let reference else { throw ShortcutError.unavailable }
        hotKeys[id] = (reference, action)
        return id
    }

    func unregister(_ id: UInt32) {
        guard let hotKey = hotKeys.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(hotKey.reference)
    }

    private func installHandler() throws {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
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
            let address = UInt(bitPattern: context)
            // Carbon delivers these events on the main thread.
            return MainActor.assumeIsolated {
                guard let pointer = UnsafeRawPointer(bitPattern: address) else { return OSStatus(eventNotHandledErr) }
                let hotKeys = Unmanaged<CarbonHotKeys>.fromOpaque(pointer).takeUnretainedValue()
                guard let hotKey = hotKeys.hotKeys[number] else { return OSStatus(eventNotHandledErr) }
                hotKey.action()
                return noErr
            }
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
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
    func arm(_ action: @escaping @MainActor () -> Void) {
        disarm()
        id = try? hotKeys.register(.escape, action: action)
    }

    func disarm() {
        if let id { hotKeys.unregister(id) }
        id = nil
    }
}
