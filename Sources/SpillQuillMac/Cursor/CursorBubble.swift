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

    /// `chip`, such as "Offline · Parakeet", goes to the right of the capsule.
    func draw(_ capsule: any Capsule, chip: String? = nil, accessibilityDescription: String) {
        let image = capsule.image(scale: Self.scale, accessibilityDescription: accessibilityDescription)
        imageView.image = chip.map { Self.adding(Chip(text: $0), to: image) } ?? image
        let size = imageView.image?.size ?? Self.size
        if panel.frame.size != size {
            panel.setFrame(NSRect(origin: panel.frame.origin, size: size), display: false)
        }
    }

    /// Small and orange, with a symbol that says the connection is gone.
    struct Chip {
        static let gap = 4.0
        static let height = 18.0
        static var font: NSFont { .systemFont(ofSize: 10, weight: .semibold) }
        static let symbol = NSImage(systemSymbolName: "wifi.slash", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold).applying(.init(paletteColors: [.white])))

        let text: String

        var width: Double {
            let text = (text as NSString).size(withAttributes: [.font: Self.font]).width
            return 8 + (Self.symbol?.size.width ?? 0) + 4 + text + 8
        }

        @MainActor
        func draw(in bounds: NSRect) {
            NSColor.systemOrange.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
            var x = bounds.minX + 8
            if let symbol = Self.symbol {
                symbol.draw(in: NSRect(
                    x: x, y: bounds.midY - symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height
                ))
                x += symbol.size.width + 4
            }
            let attributes: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.white]
            let size = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(at: NSPoint(x: x, y: bounds.midY - size.height / 2), withAttributes: attributes)
        }
    }

    /// The capsule on the left, the chip on the right, both centered vertically.
    static func adding(_ chip: Chip, to capsule: NSImage) -> NSImage {
        let height = max(capsule.size.height, Chip.height)
        let size = NSSize(width: capsule.size.width + Chip.gap + chip.width, height: height)
        let image = NSImage(size: size, flipped: false) { _ in
            capsule.draw(in: NSRect(
                x: 0, y: (height - capsule.size.height) / 2, width: capsule.size.width, height: capsule.size.height
            ))
            chip.draw(in: NSRect(
                x: capsule.size.width + Chip.gap, y: (height - Chip.height) / 2, width: chip.width, height: Chip.height
            ))
            return true
        }
        image.accessibilityDescription = capsule.accessibilityDescription
        return image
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
        panel.setFrameOrigin(Self.origin(near: screen == nil ? nil : flipped, in: area, size: panel.frame.size))
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// Just below the cursor, above it if there is no room, or at the bottom of the screen if the cursor is unknown.
    /// The capsule, which comes first, is the part centered under the cursor.
    static func origin(near cursor: CGRect?, in area: CGRect, size: CGSize = size) -> CGPoint {
        let gap = 6.0, margin = 4.0
        guard let cursor else { return CGPoint(x: area.midX - size.width / 2, y: area.minY + 16) }
        let x = min(max(cursor.midX - Self.size.width / 2, area.minX + margin), area.maxX - size.width - margin)
        let below = cursor.minY - gap - size.height
        let above = min(cursor.maxY + gap, area.maxY - size.height - margin)
        return CGPoint(x: x, y: below >= area.minY + margin ? below : above)
    }
}
