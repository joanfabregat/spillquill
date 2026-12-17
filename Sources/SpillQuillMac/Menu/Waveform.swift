import AppKit

/// Bars that follow the voice, next to a microphone in a red capsule.
struct Waveform: Capsule {
    static let barCount = 9

    let color = NSColor.systemRed
    private(set) var level = 0.0
    private var time = 0.0

    mutating func advance(level target: Double, elapsed: Double) {
        time += elapsed
        // Rises at once with the voice and falls slowly, so that it does not flicker between syllables.
        let speed = target > level ? 25.0 : 7.0
        level += (min(max(target, 0), 1) - level) * min(speed * elapsed, 1)
    }

    /// The height of each bar from 0 to 1. Never quite flat, so that silence also looks like recording.
    var heights: [Double] {
        (0..<Self.barCount).map { index in
            let middle = Double(Self.barCount - 1) / 2
            let distance = abs(Double(index) - middle) / middle
            let ripple = 0.5 + 0.5 * sin(time * 9 - Double(index) * 0.9)
            return 0.14 + (0.06 + 0.8 * level * (1 - 0.45 * distance)) * (0.35 + 0.65 * ripple)
        }
    }

    @MainActor
    func drawContent(in bounds: NSRect) {
        if let microphone = Self.microphone {
            let size = microphone.size
            microphone.draw(in: NSRect(
                x: 12.5 - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height
            ))
        }
        NSColor.white.setFill()
        let barWidth = 2.0, step = 4.0, tallest = bounds.height - 6
        for (index, height) in heights.enumerated() {
            let bar = NSRect(
                x: 21 + Double(index) * step, y: bounds.midY - height * tallest / 2,
                width: barWidth, height: height * tallest
            )
            NSBezierPath(roundedRect: bar, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
        }
    }

    private static let microphone = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [.white])))
}
