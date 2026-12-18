import AppKit

/// A few words in a gray capsule, such as who made the last transcript.
struct CapsuleLabel: Capsule {
    let text: String
    let color = NSColor(white: 0.38, alpha: 1)

    mutating func advance(level: Double, elapsed: Double) {}

    @MainActor
    func drawContent(in bounds: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .semibold), .foregroundColor: NSColor.white,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(
            at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes
        )
    }
}
