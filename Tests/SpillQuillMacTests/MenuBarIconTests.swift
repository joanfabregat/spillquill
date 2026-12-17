import AppKit
import Testing
@testable import SpillQuillMac

@MainActor
struct MenuBarIconTests {
    private let storage = TemporaryDefaults()

    /// Draws the icon and counts the pixels that it covers.
    private func covered(_ icon: MenuBarIcon) throws -> Double {
        let image = icon.image(size: 48)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 48, pixelsHigh: 48, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: 48, height: 48))
        NSGraphicsContext.restoreGraphicsState()
        let pixels = (0..<48).flatMap { x in (0..<48).map { y in bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0 } }
        return pixels.filter { $0 > 0.5 }.count.double / Double(pixels.count)
    }

    @Test(arguments: MenuBarIcon.allCases) func drawsAVisibleShape(icon: MenuBarIcon) throws {
        #expect(icon.image().isTemplate)
        // Neither empty nor a solid square: the cut-outs must work.
        #expect((0.15...0.6).contains(try covered(icon)))
    }

    @Test func remembersTheChoice() {
        let choice = MenuBarIconChoice(defaults: storage.defaults)
        #expect(choice.current == .inkwell)
        var changes = 0
        choice.onChange = { changes += 1 }
        choice.select(.feather)
        #expect(changes == 1)
        #expect(MenuBarIconChoice(defaults: storage.defaults).current == .feather)
    }
}

private extension Int {
    var double: Double { Double(self) }
}
