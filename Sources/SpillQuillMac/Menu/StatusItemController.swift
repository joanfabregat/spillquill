import AppKit

@MainActor
final class StatusItemController {
    private static let frameInterval = 1.0 / 20

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: DictationController
    private let icons: MenuBarIconChoice
    private let statusMenu: StatusMenu
    private let updates: Updates?
    private let bubble = CursorBubble()
    private var shownIcon: StatusIcon?
    private var shownChip: String?
    private var shownDot = false
    private var capsule: (any Capsule)?
    private var animation: Timer?

    init(controller: DictationController, statusMenu: StatusMenu, icons: MenuBarIconChoice, updates: Updates? = nil) {
        self.controller = controller
        self.updates = updates
        self.icons = icons
        self.statusMenu = statusMenu
        item.menu = statusMenu.menu
        update()
        icons.onChange = { [weak self] in
            guard let self, let shownIcon else { return }
            show(shownIcon)
        }
    }

    func update() {
        let icon = StatusIcon(controller)
        let chip = icon == .recording && controller.startedOffline ? "Offline · Parakeet" : nil
        let dot = updates?.available != nil
        if icon != shownIcon || chip != shownChip || dot != shownDot {
            shownChip = chip
            shownDot = dot
            show(icon)
        }
        let label = Self.label(icon, updateWaiting: dot)
        item.button?.setAccessibilityLabel(label)
        item.button?.toolTip = label
        statusMenu.refreshIfOpen()
    }

    /// The dot only shows while nothing else is going on.
    static func label(_ icon: StatusIcon, updateWaiting: Bool) -> String {
        icon == .idle && updateWaiting ? "\(icon.accessibilityLabel), update available" : icon.accessibilityLabel
    }

    /// The chosen icon, with a dot when a new version is waiting.
    private func idleImage() -> NSImage {
        let plain = icons.current.image()
        guard shownDot else { return plain }
        return UpdateDot.image(plain, accessibilityDescription: Self.label(.idle, updateWaiting: true))
    }

    private func show(_ icon: StatusIcon) {
        shownIcon = icon
        animation?.invalidate()
        animation = nil
        capsule = icon.capsule
        guard capsule != nil else {
            bubble.hide()
            item.length = NSStatusItem.squareLength
            item.button?.image = icon == .idle ? idleImage() : icon.image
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
        // Only next to the cursor: the menu bar keeps its usual width.
        bubble.draw(
            capsule, chip: shownChip,
            accessibilityDescription: shownChip == nil ? label : "\(label), offline: Parakeet transcribes"
        )
    }
}
