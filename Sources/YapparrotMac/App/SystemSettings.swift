import AppKit

@MainActor
enum SystemSettings {
    static func openMicrophone() { open("Privacy_Microphone") }
    static func openAccessibility() { open("Privacy_Accessibility") }

    private static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
