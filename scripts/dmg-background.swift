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
/// The ink of the app icon's bottle, and a warm paper that picks up its amber.
let ink = NSColor(srgbRed: 0.11, green: 0.14, blue: 0.24, alpha: 1)
let paper = NSColor(srgbRed: 0.99, green: 0.97, blue: 0.93, alpha: 1)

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

    // Warm paper at the top, fading to white.
    NSGradient(starting: paper, ending: .white)!.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

    // The arrow: a straight line of ink dots between the two icons, ending in a head. Raise lift to arch it.
    let start = flip(CGPoint(x: app.x + 86, y: app.y)), end = flip(CGPoint(x: applications.x - 86, y: applications.y))
    let lift = 0.0
    func arc(_ t: Double) -> CGPoint {
        let control1 = CGPoint(x: start.x + 45, y: start.y + lift), control2 = CGPoint(x: end.x - 55, y: end.y + lift)
        let u = 1 - t
        return CGPoint(
            x: u * u * u * start.x + 3 * u * u * t * control1.x + 3 * u * t * t * control2.x + t * t * t * end.x,
            y: u * u * u * start.y + 3 * u * u * t * control1.y + 3 * u * t * t * control2.y + t * t * t * end.y
        )
    }
    // Points close together along the arc, to place the dots at even distances.
    let samples = (0...400).map { arc(Double($0) / 400) }
    var walked = [0.0]
    for (a, b) in zip(samples, samples.dropFirst()) { walked.append(walked.last! + hypot(b.x - a.x, b.y - a.y)) }
    let length = walked.last!, spacing = 11.0, radius = 2.6
    // The dots stop short of the head, so that it reads as one arrow.
    var distance = 0.0
    while distance <= length - 12 {
        let index = walked.firstIndex { $0 >= distance } ?? samples.count - 1
        let point = samples[index]
        // Lighter at the app, darker towards Applications.
        ink.withAlphaComponent(0.25 + 0.45 * distance / length).setFill()
        NSBezierPath(ovalIn: NSRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            .fill()
        distance += spacing
    }
    // The head leans half as much as the arc at its end, which reads as pointing at the folder.
    let before = samples[samples.count - 6], angle = atan2(end.y - before.y, end.x - before.x) * 0.5
    func turned(_ back: Double, _ side: Double) -> CGPoint {
        CGPoint(
            x: end.x - back * cos(angle) + side * sin(angle),
            y: end.y - back * sin(angle) - side * cos(angle)
        )
    }
    let head = NSBezierPath()
    head.move(to: turned(12, 10))
    head.line(to: end)
    head.line(to: turned(12, -10))
    head.lineWidth = 4
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    ink.withAlphaComponent(0.75).setStroke()
    head.stroke()

    // The caption, under the icons' names.
    let caption = NSAttributedString(
        string: "Drag SpillQuill to Applications",
        attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: ink.withAlphaComponent(0.7),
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
