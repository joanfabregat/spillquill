import SwiftUI

/// Ink is the surface, honey marks what you act on or what is alive.
enum Ink {
    static let background = Color(hex: 0x16243F)
    static let card = Color(hex: 0x22335A)
    /// The iPad's side panel, a shade under the window.
    static let panel = Color(hex: 0x14213A)
    #if os(iOS)
    /// "iPhone" or "iPad", for texts that name the device.
    @MainActor static var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    #endif
    static let line = Color(hex: 0x2C3D60)
    static let rest = Color(hex: 0x46557A)
    static let text = Color(hex: 0xF2F4F8)
    static let secondary = Color(hex: 0x9AA6BD)
    static let key = Color(hex: 0xDCE2EC)
    static let honey = Color(hex: 0xFFC83D)
    static let stop = Color(hex: 0xE0352B)
    static let good = Color(hex: 0x7FD39A)

    /// Dictated text, set apart from the app around it.
    static func words(_ size: CGFloat) -> Font { .system(size: size, design: .serif) }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255
        )
    }
}

/// The ink bottle: SpillQuill's mark, and its record button.
struct Bottle: View {
    enum Mark { case bars, stop, dots }

    var mark = Mark.bars
    var fill = Ink.honey
    var markColor = Ink.background

    /// How far below the middle the marks sit, as a share of the height. Lift a bottle by this to put its marks on a line.
    static let markDrop: CGFloat = (405 - 6) / 570 - 0.5

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 428, size.height / 570)
            let origin = CGPoint(
                x: (size.width - 428 * scale) / 2 + 4 * scale, y: (size.height - 570 * scale) / 2 - 6 * scale
            )
            let transform = CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: scale, y: scale)
            context.fill(Self.outline.applying(transform), with: .color(fill))
            switch mark {
            case .bars:
                var bars = Path()
                for (x, top, bottom) in Self.bars {
                    bars.move(to: CGPoint(x: x, y: top))
                    bars.addLine(to: CGPoint(x: x, y: bottom))
                }
                context.stroke(
                    bars.applying(transform), with: .color(markColor),
                    style: StrokeStyle(lineWidth: 30 * scale, lineCap: .round)
                )
            case .stop:
                let square = Path(roundedRect: CGRect(x: 140, y: 335, width: 140, height: 140), cornerRadius: 26)
                context.fill(square.applying(transform), with: .color(markColor))
            case .dots:
                for (index, x) in [120.0, 210, 300].enumerated() {
                    let dot = Path(ellipseIn: CGRect(x: x - 30, y: 375, width: 60, height: 60))
                    context.fill(dot.applying(transform), with: .color(markColor.opacity([1, 0.65, 0.35][index])))
                }
            }
        }
        .aspectRatio(428 / 570, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private static let bars: [(CGFloat, CGFloat, CGFloat)] = [
        (70, 375, 435), (126, 340, 470), (182, 305, 505), (238, 360, 450), (294, 325, 485), (350, 370, 440),
    ]

    /// Drawn on a 428 × 570 grid.
    private static let outline: Path = {
        var path = Path(roundedRect: CGRect(x: 100, y: 16, width: 220, height: 104), cornerRadius: 34)
        path.move(to: CGPoint(x: 138, y: 152))
        path.addLine(to: CGPoint(x: 282, y: 152))
        path.addCurve(to: CGPoint(x: 366, y: 242), control1: CGPoint(x: 288, y: 210), control2: CGPoint(x: 318, y: 220))
        path.addCurve(to: CGPoint(x: 420, y: 325), control1: CGPoint(x: 400, y: 258), control2: CGPoint(x: 420, y: 290))
        path.addLine(to: CGPoint(x: 420, y: 480))
        path.addArc(tangent1End: CGPoint(x: 420, y: 568), tangent2End: CGPoint(x: 332, y: 568), radius: 88)
        path.addLine(to: CGPoint(x: 88, y: 568))
        path.addArc(tangent1End: CGPoint(x: 0, y: 568), tangent2End: CGPoint(x: 0, y: 480), radius: 88)
        path.addLine(to: CGPoint(x: 0, y: 325))
        path.addCurve(to: CGPoint(x: 54, y: 242), control1: CGPoint(x: 0, y: 290), control2: CGPoint(x: 20, y: 258))
        path.addCurve(to: CGPoint(x: 138, y: 152), control1: CGPoint(x: 102, y: 220), control2: CGPoint(x: 132, y: 210))
        path.closeSubpath()
        return path
    }()
}

/// A flat line at rest. While you speak it follows your voice. Drawn as a shape: a `Canvas` stops drawing in the
/// keyboard once it has recorded.
struct InkLine: View {
    /// Nil draws the line at rest.
    var level: Double?
    var color = Ink.honey
    var rest = Ink.rest
    var lineWidth: CGFloat = 2.2

    var body: some View {
        if let level {
            TimelineView(.animation) { timeline in
                Wave(level: level, time: timeline.date.timeIntervalSinceReferenceDate)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
            .accessibilityHidden(true)
        } else {
            Flat()
                .stroke(rest, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .accessibilityHidden(true)
        }
    }

    private struct Flat: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX + 1, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.midY))
            return path
        }
    }

    private struct Wave: Shape {
        let level: Double
        let time: Double

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let size = rect.size
            let middle = size.height / 2
            let height = middle * 0.9 * max(0.08, min(level, 1))
            for x in stride(from: 1.0, through: size.width - 1, by: 2) {
                let along = x / size.width
                // Strongest in the middle, calm at both ends.
                let envelope = sin(.pi * along) * (0.35 + 0.65 * (0.5 + 0.5 * sin(x * 0.047 + time * 1.7)))
                let y = middle + height * envelope * (0.62 * sin(x * 0.36 - time * 9) + 0.38 * sin(x * 0.21 + time * 5))
                if x == 1 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            return path
        }
    }
}

/// The record button: a microphone on honey, a stop square on red while recording, and dots while the text is written.
struct RecordButtonFace: View {
    enum State { case ready, recording, writing }

    var state = State.ready
    var diameter: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(state == .recording ? Ink.stop : Ink.honey)
            switch state {
            case .ready:
                StudioMic(color: Ink.background, cut: Ink.honey).frame(width: diameter * 0.66, height: diameter * 0.66)
            case .recording:
                RoundedRectangle(cornerRadius: diameter * 0.08)
                    .fill(.white)
                    .frame(width: diameter * 0.34, height: diameter * 0.34)
            case .writing:
                HStack(spacing: diameter * 0.08) {
                    ForEach(0..<3) { index in
                        Circle().fill(Ink.background.opacity([1, 0.65, 0.35][index]))
                            .frame(width: diameter * 0.13, height: diameter * 0.13)
                    }
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

/// A studio microphone: a rounded head with grille slots, a cradle, a short stem and a flat base. Drawn on a
/// 100 × 100 grid; `cut` is the colour behind it, which the slots show through. Shapes, not a `Canvas`, like `InkLine`.
struct StudioMic: View {
    var color: Color
    var cut: Color

    var body: some View {
        ZStack {
            Part { grid in
                grid = grid.union(Path(roundedRect: CGRect(x: 29, y: 3, width: 42, height: 64), cornerRadius: 21))
                var cradle = Path()
                cradle.move(to: CGPoint(x: 15, y: 43))
                cradle.addLine(to: CGPoint(x: 15, y: 49))
                cradle.addArc(center: CGPoint(x: 50, y: 49), radius: 35, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
                cradle.addLine(to: CGPoint(x: 85, y: 43))
                grid = grid.union(cradle.strokedPath(StrokeStyle(lineWidth: 7.5, lineCap: .round)))
                grid = grid.union(Path(CGRect(x: 46.25, y: 83, width: 7.5, height: 7)))
                grid = grid.union(Path(roundedRect: CGRect(x: 34, y: 88.5, width: 32, height: 7.5), cornerRadius: 3.75))
            }
            .fill(color)
            Part { grid in
                for y in [24.0, 34, 44] {
                    for x in [23.0, 61] {
                        grid.addPath(Path(roundedRect: CGRect(x: x, y: y, width: 16, height: 4.5), cornerRadius: 2.25))
                    }
                }
            }
            .fill(cut)
        }
        .accessibilityHidden(true)
    }

    /// Fits a drawing on the grid into the space it gets.
    private struct Part: Shape {
        let draw: @Sendable (inout Path) -> Void

        func path(in rect: CGRect) -> Path {
            var grid = Path()
            draw(&grid)
            let k = min(rect.width, rect.height) / 100
            return grid.applying(
                CGAffineTransform(translationX: rect.midX - 50 * k, y: rect.midY - 50 * k).scaledBy(x: k, y: k)
            )
        }
    }
}
