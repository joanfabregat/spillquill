import AppKit

@MainActor
enum SystemSettings {
    static func openMicrophone() { open("com.apple.preference.security?Privacy_Microphone") }
    static func openAccessibility() { open("com.apple.preference.security?Privacy_Accessibility") }
    static func openKeyboard() { open("com.apple.Keyboard-Settings.extension") }

    private static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
