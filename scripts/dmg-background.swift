// Draws the background of the disk image's window: a soft arrow from the app to the Applications folder, and a
// short caption. The icons themselves are Finder's, placed by scripts/package.sh at the spots this leaves free.
//   swift scripts/dmg-background.swift macos/dmg
// Writes background.png and background@2x.png into that folder. Run it again after changing the drawing, and
// commit the pictures.
import AppKit

/// Must match scripts/package.sh.
let width = 540.0, height = 380.0
/// The centres of the two icons, from the top left, as Finder counts.
let app = CGPoint(x: 140, y: 170), applications = CGPoint(x: 400, y: 170)
let purple = NSColor(srgbRed: 0.49, green: 0.33, blue: 0.93, alpha: 1)

func draw(scale: Double, to url: URL) throws {
    let pixels = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    pixels.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
    // AppKit counts from the bottom.
    func flip(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: height - point.y) }

    // A light background with a faint purple glow from the top.
    NSGradient(
        starting: NSColor(srgbRed: 0.97, green: 0.96, blue: 1, alpha: 1),
        ending: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    )!.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

    // The arrow: a gentle curve with a rounded head, between the two icons.
    let start = flip(CGPoint(x: app.x + 78, y: app.y)), end = flip(CGPoint(x: applications.x - 78, y: applications.y))
    let shaft = NSBezierPath()
    shaft.move(to: start)
    shaft.curve(
        to: end,
        controlPoint1: CGPoint(x: start.x + 30, y: start.y + 18),
        controlPoint2: CGPoint(x: end.x - 30, y: end.y + 18)
    )
    shaft.lineWidth = 5
    shaft.lineCapStyle = .round
    purple.withAlphaComponent(0.55).setStroke()
    shaft.setLineDash([0.1, 11], count: 2, phase: 0)
    shaft.stroke()
    let head = NSBezierPath()
    head.move(to: CGPoint(x: end.x - 13, y: end.y + 11))
    head.line(to: end)
    head.line(to: CGPoint(x: end.x - 13, y: end.y - 11))
    head.lineWidth = 5
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    purple.withAlphaComponent(0.8).setStroke()
    head.stroke()

    // The caption, under the icons' names.
    let caption = NSAttributedString(
        string: "Drag SpillQuill to Applications",
        attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor(srgbRed: 0.35, green: 0.33, blue: 0.42, alpha: 1),
        ]
    )
    let size = caption.size()
    caption.draw(at: CGPoint(x: (width - size.width) / 2, y: 52))

    NSGraphicsContext.restoreGraphicsState()
    try pixels.representation(using: .png, properties: [:])!.write(to: url)
}

let folder = URL(filePath: CommandLine.arguments.dropFirst().first ?? "macos/dmg", directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
try draw(scale: 1, to: folder.appending(path: "background.png"))
try draw(scale: 2, to: folder.appending(path: "background@2x.png"))
print("Wrote background.png and background@2x.png in \(folder.path)")
