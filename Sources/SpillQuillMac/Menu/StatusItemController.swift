import AppKit

@MainActor
final class StatusItemController {
    private static let frameInterval = 1.0 / 20

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: DictationController
    private let statusMenu: StatusMenu
    private let bubble = CursorBubble()
    private var shownIcon: StatusIcon?
    private var capsule: (any Capsule)?
    private var animation: Timer?

    init(controller: DictationController, statusMenu: StatusMenu) {
        self.controller = controller
        self.statusMenu = statusMenu
        item.menu = statusMenu.menu
        update()
    }

    func update() {
        let icon = StatusIcon(controller)
        if icon != shownIcon { show(icon) }
        item.button?.setAccessibilityLabel(icon.accessibilityLabel)
        item.button?.toolTip = icon.accessibilityLabel
        statusMenu.refreshIfOpen()
    }

    private func show(_ icon: StatusIcon) {
        shownIcon = icon
        animation?.invalidate()
        animation = nil
        capsule = icon.capsule
        guard capsule != nil else {
            bubble.hide()
            item.length = NSStatusItem.squareLength
            item.button?.image = icon.image
            return
        }
        item.length = CapsuleSize.normal.width + 8
        drawCapsule()
        bubble.show()
        animate()
    }

    private func animate() {
        // With Reduce Motion the capsule still shows that something is going on, only calmly.
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let interval = reduceMotion ? 0.5 : Self.frameInterval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.capsule?.advance(level: self.controller.inputLevel, elapsed: interval)
                self.drawCapsule()
            }
        }
        // Common modes, so that it keeps moving while the menu is open.
        RunLoop.main.add(timer, forMode: .common)
        animation = timer
    }

    private func drawCapsule() {
        guard let capsule, let label = shownIcon?.accessibilityLabel else { return }
        item.button?.image = capsule.image(accessibilityDescription: label)
        bubble.draw(capsule, accessibilityDescription: label)
    }
}
