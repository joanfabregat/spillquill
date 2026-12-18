import AppKit
import SwiftUI
import SpillQuillCore

/// Helps with everything the app needs before the first dictation. Opens by itself until a service is set up.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let system = SystemStatus()
    private let recorder: ShortcutRecorder
    private let check: MicrophoneCheck
    private let onClose: @MainActor () -> Void

    init(
        vendors: VendorSetup, shortcut: GlobalShortcut, microphone: MicrophoneChoice,
        selectVendor: @escaping @MainActor (Vendor) -> Void, fix: @escaping @MainActor (Problem.Remedy) -> Void, onClose: @escaping @MainActor () -> Void
    ) {
        recorder = ShortcutRecorder(shortcut: shortcut)
        check = MicrophoneCheck(choice: microphone)
        self.onClose = onClose
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        super.init()
        let hosting = NSHostingController(rootView: SetupView(
            flow: SetupFlow(vendors: vendors, shortcut: shortcut), system: system, recorder: recorder,
            shortcut: shortcut, microphone: microphone, check: check, selectVendor: selectVendor, fix: fix,
            finish: { [weak self] in self?.window.close() }
        ))
        // The window is as high as each step needs.
        hosting.sizingOptions = .preferredContentSize
        window.contentViewController = hosting
        window.title = "Set Up SpillQuill"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
    }

    func show() {
        system.refresh()
        Alerts.bringToFront(window)
    }

    func refresh() { system.refresh() }

    func windowDidResignKey(_ notification: Notification) { recorder.stop() }

    func windowWillClose(_ notification: Notification) {
        check.stop()
        Alerts.windowWillClose(window)
        onClose()
    }
}
