import AppKit

/// Shows the capsule next to the text cursor, where the user is looking while dictating.
@MainActor
final class CursorBubble {
    private static let scale = 1.3
    static let size = NSSize(width: CapsuleSize.normal.width * scale, height: CapsuleSize.normal.height * scale)

    private let panel: NSPanel
    private let imageView = NSImageView()
    private var following: Task<Void, Never>?

    init() {
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        panel.contentView = imageView
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // It must never get in the way of the app being dictated into.
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
    }

    /// Follows the cursor until `hide()`, because the text goes wherever the cursor is in the end.
    func show() {
        guard following == nil else { return }
        following = Task { [weak self] in
            while !Task.isCancelled {
                let frontApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
                // Not on the main thread: the other app may take its time to answer.
                let cursor = await Task.detached { Edition.locateCursor(frontApp: frontApp) }.value
                guard !Task.isCancelled, let self else { return }
                move(to: cursor)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func hide() {
        following?.cancel()
        following = nil
        panel.orderOut(nil)
    }

    func draw(_ capsule: any Capsule, accessibilityDescription: String) {
        imageView.image = capsule.image(scale: Self.scale, accessibilityDescription: accessibilityDescription)
    }

    private func move(to cursor: CGRect?) {
        guard let mainScreen = NSScreen.screens.first else { return }
        // Accessibility measures down from the top of the main screen, AppKit up from its bottom.
        let flipped = cursor.map {
            CGRect(x: $0.minX, y: mainScreen.frame.maxY - $0.maxY, width: $0.width, height: $0.height)
        }
        let screen = flipped.flatMap { cursor in
            NSScreen.screens.first { $0.frame.contains(CGPoint(x: cursor.midX, y: cursor.midY)) }
        }
        let area = (screen ?? NSScreen.main ?? mainScreen).visibleFrame
        panel.setFrameOrigin(Self.origin(near: screen == nil ? nil : flipped, in: area))
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// Just below the cursor, above it if there is no room, or at the bottom of the screen if the cursor is unknown.
    static func origin(near cursor: CGRect?, in area: CGRect) -> CGPoint {
        let gap = 6.0, margin = 4.0
        guard let cursor else { return CGPoint(x: area.midX - size.width / 2, y: area.minY + 40) }
        let x = min(max(cursor.midX - size.width / 2, area.minX + margin), area.maxX - size.width - margin)
        let below = cursor.minY - gap - size.height
        let above = min(cursor.maxY + gap, area.maxY - size.height - margin)
        return CGPoint(x: x, y: below >= area.minY + margin ? below : above)
    }
}
