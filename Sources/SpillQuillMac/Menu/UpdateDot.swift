import AppKit

/// The menu bar icon with a small purple dot at its top right, which says that a new version is waiting.
enum UpdateDot {
    static let diameter = 6.0

    /// The icon keeps the colour of the menu bar. The dot stays purple, so the image is not a template.
    static func image(_ icon: NSImage, accessibilityDescription: String) -> NSImage {
        let image = NSImage(size: icon.size, flipped: false) { rect in
            // Drawn each time, so that the icon follows a light or dark menu bar like the plain one does.
            icon.draw(in: rect)
            NSColor.labelColor.set()
            rect.fill(using: .sourceAtop)
            let dot = NSRect(
                x: rect.maxX - diameter, y: rect.maxY - diameter, width: diameter, height: diameter
            )
            // A clear ring around the dot keeps it apart from the icon.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.systemPurple.set()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = accessibilityDescription
        return image
    }
}
