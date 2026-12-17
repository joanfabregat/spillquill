import AppKit
import Observation

/// The picture in the menu bar while nothing is going on. The user picks one under General.
enum MenuBarIcon: String, CaseIterable, Identifiable {
    case inkwell, feather, glassInkwell

    static let defaultsKey = "menuBarIcon"

    var id: Self { self }

    var name: String {
        switch self {
        case .inkwell: "Inkwell"
        case .feather: "Feather"
        case .glassInkwell: "Glass inkwell"
        }
    }

    /// Drawn on a grid of 24 by 24, like the mockups, and shown at the size of the menu bar's own icons.
    func image(size: Double = 18, accessibilityDescription: String? = "SpillQuill") -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { bounds in
            NSGraphicsContext.current?.cgContext.scaleBy(x: bounds.width / 24, y: bounds.height / 24)
            NSColor.black.set()
            draw()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }

    private func draw() {
        switch self {
        case .inkwell:
            NSBezierPath(roundedRect: NSRect(x: 7.4, y: 1.2, width: 9.2, height: 4), xRadius: 1.5, yRadius: 1.5).fill()
            let body = NSBezierPath()
            body.move(to: NSPoint(x: 8.8, y: 6.6))
            body.line(to: NSPoint(x: 15.2, y: 6.6))
            body.curve(to: NSPoint(x: 18.6, y: 9.4), controlPoint1: NSPoint(x: 15.5, y: 8.2), controlPoint2: NSPoint(x: 17, y: 8.7))
            body.curve(to: NSPoint(x: 21, y: 12.9), controlPoint1: NSPoint(x: 20.3, y: 10.1), controlPoint2: NSPoint(x: 21, y: 11.4))
            body.line(to: NSPoint(x: 21, y: 18.8))
            body.curve(to: NSPoint(x: 17.2, y: 22.6), controlPoint1: NSPoint(x: 21, y: 20.9), controlPoint2: NSPoint(x: 19.3, y: 22.6))
            body.line(to: NSPoint(x: 6.8, y: 22.6))
            body.curve(to: NSPoint(x: 3, y: 18.8), controlPoint1: NSPoint(x: 4.7, y: 22.6), controlPoint2: NSPoint(x: 3, y: 20.9))
            body.line(to: NSPoint(x: 3, y: 12.9))
            body.curve(to: NSPoint(x: 5.4, y: 9.4), controlPoint1: NSPoint(x: 3, y: 11.4), controlPoint2: NSPoint(x: 3.7, y: 10.1))
            body.curve(to: NSPoint(x: 8.8, y: 6.6), controlPoint1: NSPoint(x: 7, y: 8.7), controlPoint2: NSPoint(x: 8.5, y: 8.2))
            body.close()
            body.fill()
            // A sound wave cut out of the ink.
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            for (x, height) in [(8.4, 2.4), (12, 6.8), (15.6, 3.8)] {
                NSBezierPath(
                    roundedRect: NSRect(x: x - 0.95, y: 15.8 - (height + 1.9) / 2, width: 1.9, height: height + 1.9),
                    xRadius: 0.95, yRadius: 0.95
                ).fill()
            }
        case .feather:
            let transform = NSAffineTransform()
            transform.translateX(by: 12.2, yBy: 11.6)
            transform.rotate(byDegrees: 38)
            transform.scale(by: 1.06)
            transform.concat()
            let vane = NSBezierPath()
            vane.move(to: NSPoint(x: 0.5, y: -11.4))
            vane.curve(to: NSPoint(x: 2, y: 5.4), controlPoint1: NSPoint(x: 6.4, y: -8.6), controlPoint2: NSPoint(x: 7, y: -1.4))
            vane.line(to: NSPoint(x: -1.8, y: 5.4))
            vane.curve(to: NSPoint(x: 0.5, y: -11.4), controlPoint1: NSPoint(x: -6.6, y: -0.4), controlPoint2: NSPoint(x: -5.6, y: -8))
            vane.close()
            vane.fill()
            let nib = NSBezierPath()
            nib.move(to: NSPoint(x: -1.3, y: 5))
            nib.line(to: NSPoint(x: 1.5, y: 5))
            nib.line(to: NSPoint(x: 0.1, y: 11.4))
            nib.close()
            nib.fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            let shaft = NSBezierPath()
            shaft.move(to: NSPoint(x: 0.1, y: -4.2))
            shaft.line(to: NSPoint(x: 0.1, y: 5.6))
            shaft.lineWidth = 1.5
            shaft.lineCapStyle = .round
            shaft.stroke()
        case .glassInkwell:
            NSBezierPath(roundedRect: NSRect(x: 7.6, y: 1.4, width: 8.8, height: 3.8), xRadius: 1.4, yRadius: 1.4).fill()
            let glass = NSBezierPath()
            glass.move(to: NSPoint(x: 9.4, y: 6.4))
            glass.line(to: NSPoint(x: 9.4, y: 7))
            glass.curve(to: NSPoint(x: 4, y: 13), controlPoint1: NSPoint(x: 9.4, y: 8.6), controlPoint2: NSPoint(x: 4, y: 8.8))
            glass.line(to: NSPoint(x: 4, y: 18.6))
            glass.curve(to: NSPoint(x: 7.2, y: 21.8), controlPoint1: NSPoint(x: 4, y: 20.4), controlPoint2: NSPoint(x: 5.4, y: 21.8))
            glass.line(to: NSPoint(x: 16.8, y: 21.8))
            glass.curve(to: NSPoint(x: 20, y: 18.6), controlPoint1: NSPoint(x: 18.6, y: 21.8), controlPoint2: NSPoint(x: 20, y: 20.4))
            glass.line(to: NSPoint(x: 20, y: 13))
            glass.curve(to: NSPoint(x: 14.6, y: 7), controlPoint1: NSPoint(x: 20, y: 8.8), controlPoint2: NSPoint(x: 14.6, y: 8.6))
            glass.line(to: NSPoint(x: 14.6, y: 6.4))
            glass.lineWidth = 1.7
            glass.lineCapStyle = .round
            glass.stroke()
            let ink = NSBezierPath()
            ink.move(to: NSPoint(x: 6.2, y: 14.6))
            ink.curve(to: NSPoint(x: 12, y: 14.6), controlPoint1: NSPoint(x: 8.2, y: 13), controlPoint2: NSPoint(x: 9.8, y: 13))
            ink.curve(to: NSPoint(x: 17.8, y: 14.6), controlPoint1: NSPoint(x: 14.2, y: 16.2), controlPoint2: NSPoint(x: 15.8, y: 16.2))
            ink.line(to: NSPoint(x: 17.8, y: 18.4))
            ink.curve(to: NSPoint(x: 16.5, y: 19.7), controlPoint1: NSPoint(x: 17.8, y: 19.1), controlPoint2: NSPoint(x: 17.2, y: 19.7))
            ink.line(to: NSPoint(x: 7.5, y: 19.7))
            ink.curve(to: NSPoint(x: 6.2, y: 18.4), controlPoint1: NSPoint(x: 6.8, y: 19.7), controlPoint2: NSPoint(x: 6.2, y: 19.1))
            ink.close()
            ink.fill()
        }
    }
}

/// Which icon the user picked.
@MainActor
@Observable
final class MenuBarIconChoice {
    private(set) var current: MenuBarIcon
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        current = defaults.string(forKey: MenuBarIcon.defaultsKey).flatMap(MenuBarIcon.init) ?? .inkwell
    }

    func select(_ icon: MenuBarIcon) {
        current = icon
        defaults.set(icon.rawValue, forKey: MenuBarIcon.defaultsKey)
        onChange?()
    }
}
