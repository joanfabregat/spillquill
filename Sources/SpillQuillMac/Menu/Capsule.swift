import AppKit

/// What a capsule shows, in the menu bar and next to the text cursor. All have the same size, so that going from
/// one to the next moves nothing.
protocol Capsule {
    var color: NSColor { get }
    /// `level` is the loudness from 0 to 1, `elapsed` the seconds since the previous call.
    mutating func advance(level: Double, elapsed: Double)
    @MainActor func drawContent(in bounds: NSRect)
}

enum CapsuleSize {
    static let normal = NSSize(width: 62, height: 18)
}

extension Capsule {
    @MainActor
    func image(scale: Double = 1, accessibilityDescription: String) -> NSImage {
        let bounds = NSRect(origin: .zero, size: CapsuleSize.normal)
        let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)
        let image = NSImage(size: size, flipped: false) { _ in
            NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)
            color.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
            drawContent(in: bounds)
            return true
        }
        image.accessibilityDescription = accessibilityDescription
        return image
    }
}
