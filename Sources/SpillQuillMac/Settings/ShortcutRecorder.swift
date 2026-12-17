import AppKit
import Observation

/// Listens for the next key combination typed in the Settings window.
@MainActor
@Observable
final class ShortcutRecorder {
    private(set) var isRecording = false

    private let shortcut: GlobalShortcut
    @ObservationIgnored private var monitor: Any?

    init(shortcut: GlobalShortcut) {
        self.shortcut = shortcut
    }

    func start() {
        guard !isRecording else { return }
        isRecording = true
        shortcut.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let typed = Shortcut(keyCode: event.keyCode, flags: event.modifierFlags)
            let isRepeat = event.isARepeat
            MainActor.assumeIsolated {
                if !isRepeat { self?.receive(typed) }
            }
            return nil
        }
    }

    func stop() {
        guard isRecording else { return }
        endListening()
        shortcut.activate()
    }

    private func receive(_ typed: Shortcut) {
        if typed == .escape { return stop() }
        endListening()
        shortcut.change(to: typed)
    }

    private func endListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }
}
