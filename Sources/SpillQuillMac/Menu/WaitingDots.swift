import AppKit

/// Three dots that light up in turn while the speech is being transcribed. Grey, so that it cannot be taken
/// for the red capsule of a recording.
struct WaitingDots: Capsule {
    static let count = 3
    /// The seconds until the same dot lights up again.
    private static let period = 1.2

    let color = NSColor(white: 0.38, alpha: 1)
    private var time = 0.0

    mutating func advance(level: Double, elapsed: Double) {
        time += elapsed
    }

    /// From 0 to 1. Never invisible, so that there are always three dots.
    var brightness: [Double] {
        (0..<Self.count).map { index in
            let phase = time / Self.period - Double(index) / Double(Self.count)
            return 0.35 + 0.65 * (0.5 + 0.5 * cos(phase * 2 * .pi))
        }
    }

    @MainActor
    func drawContent(in bounds: NSRect) {
        let diameter = 5.0, step = 10.0
        for (index, brightness) in brightness.enumerated() {
            let center = bounds.midX + (Double(index) - Double(Self.count - 1) / 2) * step
            NSColor(white: 1, alpha: brightness).setFill()
            NSBezierPath(ovalIn: NSRect(
                x: center - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter
            )).fill()
        }
    }
}
