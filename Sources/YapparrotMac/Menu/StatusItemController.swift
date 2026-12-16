import AppKit

@MainActor
final class StatusItemController {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: DictationController
    private let statusMenu: StatusMenu

    init(controller: DictationController, statusMenu: StatusMenu) {
        self.controller = controller
        self.statusMenu = statusMenu
        item.menu = statusMenu.menu
        update()
    }

    func update() {
        let icon = StatusIcon(controller)
        item.button?.image = icon.image
        item.button?.setAccessibilityLabel(icon.accessibilityLabel)
        item.button?.toolTip = icon.accessibilityLabel
        statusMenu.refreshIfOpen()
    }
}
