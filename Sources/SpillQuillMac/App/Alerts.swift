import AppKit

@MainActor
final class Alerts {
    private var isShowing = false

    /// Shows the alert from the run loop instead of right away. Inside a main actor task, a modal alert
    /// would hold up all other main actor work, such as restoring the clipboard, until it is closed.
    func show(_ problem: Problem, fix: @escaping @MainActor (Problem.Remedy) -> Void) {
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { self.run(problem, fix: fix) }
        }
    }

    func confirm(title: String, message: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: button).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        let confirmed = runModal(alert) == .alertFirstButtonReturn
        Self.returnToPreviousApp()
        return confirmed
    }

    private func run(_ problem: Problem, fix: @MainActor (Problem.Remedy) -> Void) {
        guard !isShowing else { return }
        let alert = NSAlert()
        alert.messageText = problem.title
        alert.informativeText = problem.message
        if let remedy = problem.remedy {
            alert.addButton(withTitle: remedy.buttonTitle)
            alert.addButton(withTitle: "Not Now")
        }
        if runModal(alert) == .alertFirstButtonReturn, let remedy = problem.remedy {
            fix(remedy)
        } else {
            Self.returnToPreviousApp()
        }
    }

    private func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse {
        isShowing = true
        defer { isShowing = false }
        Self.activateApp()
        return alert.runModal()
    }

    /// The newer `activate()` only asks, and macOS refuses that to an app whose menu bar item was clicked. Then its
    /// windows stay behind those of the app in front.
    static func activateApp() { NSApp.activate(ignoringOtherApps: true) }

    /// Without a Dock icon or a window, the app would stay in front and swallow the next paste.
    static func returnToPreviousApp(closing closedWindow: NSWindow? = nil) {
        let hasWindow = NSApp.windows.contains { $0 !== closedWindow && $0.isVisible && $0.styleMask.contains(.titled) }
        if !hasWindow { NSApp.hide(nil) }
    }
}
