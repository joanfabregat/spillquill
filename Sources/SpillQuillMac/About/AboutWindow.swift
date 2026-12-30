import AppKit
import SwiftUI

/// Opens from the menu, as in 5pm.
final class AboutWindow: NSWindow, NSWindowDelegate {
    /// Nil in the App Store edition, and in builds that cannot update themselves.
    init(updates: Updates?) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        title = "About SpillQuill"
        delegate = self
        contentViewController = NSHostingController(rootView: AboutView(updates: updates))
    }

    func show() {
        if !isVisible { center() }
        Alerts.bringToFront(self)
    }

    func windowWillClose(_ notification: Notification) {
        Alerts.windowWillClose(self)
    }

    /// Escape closes the window.
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

struct AboutView: View {
    let updates: Updates?

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)
            Text("SpillQuill").font(.title.bold())
            Text("Version \(Self.version)")
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if let updates { UpdateButton(updates: updates).padding(.top, 4) }
            Text("Dictation for your Mac, with the engine you choose.").padding(.top, 8)
            Text("Made by Joan Fabrégat").padding(.top, 8)
            Link("spillquill.joanfabregat.com", destination: AppIdentity.website)
            Button("Acknowledgements", action: AcknowledgementsWindow.show).padding(.top, 10)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 28)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .frame(width: 300)
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }
}

/// Looks for a new version, or installs the one that was found, and says how that went.
struct UpdateButton: View {
    let updates: Updates

    var body: some View {
        VStack(spacing: 4) {
            Button(Self.title(for: updates)) {
                if updates.available == nil { updates.checkNow() } else { updates.install() }
            }
            .disabled(updates.status == .checking)
            if let note = UpdateSettings.note(for: updates) {
                Text(note).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    static func title(for updates: Updates) -> String {
        guard let version = updates.available else { return "Check for Updates…" }
        return UpdateSettings.installTitle(for: updates, version: version)
    }
}

/// The licenses of the open-source code and model that SpillQuill uses, as the bundle script copies them.
final class AcknowledgementsWindow: NSWindow {
    private static var shown: AcknowledgementsWindow?

    static func show() {
        let window = shown ?? AcknowledgementsWindow()
        shown = window
        if !window.isVisible { window.center() }
        window.level = NSApp.keyWindow?.level ?? .normal
        window.makeKeyAndOrderFront(nil)
    }

    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        isReleasedWhenClosed = false
        isRestorable = false
        title = "Acknowledgements"
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        view.textContainerInset = NSSize(width: 12, height: 12)
        view.string = Self.text
        contentView = scroll
    }

    static var text: String {
        let model = "Parakeet Ultra, the model that transcribes on your Mac, is by NVIDIA and Moondream, under the "
            + "Creative Commons Attribution 4.0 license: https://huggingface.co/moondream/parakeet-ultra\n\n"
            + "Parakeet Quill, its writing styles, is made from it for SpillQuill, under the same license: https://huggingface.co/joanfabregat/parakeet-quill\n\n"
            + "SpillCheck, the model that corrects text on your Mac, is made for SpillQuill by Joan Fabrégat: \(AppIdentity.spillCheck)"
        guard let folder = Bundle.main.resourceURL?.appending(path: "Licenses"),
              let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        else { return model }
        let licenses = files.compactMap { $0 as? URL }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.path < $1.path }
            .compactMap { file -> String? in
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
                let name = file.path.replacingOccurrences(of: folder.path + "/", with: "")
                return "\(name)\n\(String(repeating: "=", count: name.count))\n\n\(text)"
            }
        return ([model] + licenses).joined(separator: "\n\n\n")
    }

    /// Escape closes the window.
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}
