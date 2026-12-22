import SwiftUI
import UIKit

/// How large the letter keys are.
struct LetterMetrics: Equatable {
    let keyHeight: CGFloat
    let rowGap: CGFloat
    let fontSize: CGFloat
    /// The key's letter shows above the finger, as on an iPhone. On an iPad the finger does not hide the key.
    let showsBubble: Bool

    static let portrait = LetterMetrics(keyHeight: 44, rowGap: 10, fontSize: 23, showsBubble: true)
    static let landscape = LetterMetrics(keyHeight: 32, rowGap: 6, fontSize: 20, showsBubble: true)
    static let pad = LetterMetrics(keyHeight: 56, rowGap: 10, fontSize: 24, showsBubble: false)

    static let margin: CGFloat = 4
    var height: CGFloat { 4 * keyHeight + 3 * rowGap + 2 * Self.margin }
}

struct LetterKeys: UIViewRepresentable {
    let typing: LetterTyping
    let metrics: LetterMetrics
    let isEnabled: Bool

    func makeUIView(context: Context) -> LetterPad { LetterPad(typing: typing) }

    func updateUIView(_ pad: LetterPad, context: Context) {
        pad.show(LetterPad.Look(
            layout: typing.layout, page: typing.page, shift: typing.shift, returnTitle: typing.returnTitle, metrics: metrics
        ))
        pad.setEnabled(isEnabled)
    }
}

/// The keys. One view follows all fingers, so that fast typing keeps its order and a tap between keys counts for
/// the nearest one. Drawn with labels and layers: a SwiftUI `Canvas` does not last in a keyboard.
final class LetterPad: UIView {
    struct Look: Equatable {
        let layout: LetterLayout
        let page: LetterPage
        let shift: LetterTyping.Shift
        let returnTitle: String?
        let metrics: LetterMetrics
    }

    /// A finger on a key.
    private final class Press {
        var cap: KeyCap
        var timer: Task<Void, Never>?
        var bubble: UIView?
        var menu: AlternativesMenu?
        var movesCursor = false
        var x: CGFloat

        init(cap: KeyCap, x: CGFloat) {
            self.cap = cap
            self.x = x
        }
    }

    private static let columnGap: CGFloat = 6
    private static let side: CGFloat = 4
    private let typing: LetterTyping
    private var look: Look?
    private var builtFor: (look: Look, width: CGFloat)?
    private var caps: [KeyCap] = []
    private var presses: [(touch: UITouch, press: Press)] = []

    init(typing: LetterTyping) {
        self.typing = typing
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        // Bubbles of the first row show over the recording row.
        clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(_ look: Look) {
        guard look != self.look else { return }
        self.look = look
        rebuild()
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isUserInteractionEnabled else { return }
        isUserInteractionEnabled = enabled
        alpha = enabled ? 1 : 0.4
        accessibilityElementsHidden = !enabled
        if !enabled { dropAll() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rebuild()
    }

    override func willMove(toWindow window: UIWindow?) {
        super.willMove(toWindow: window)
        if window == nil { dropAll() }
    }

    // MARK: Keys

    /// Follows a change at once, because the next finger may land before SwiftUI's next update.
    private func follow() {
        guard let look else { return }
        show(Look(
            layout: typing.layout, page: typing.page, shift: typing.shift, returnTitle: typing.returnTitle,
            metrics: look.metrics
        ))
    }

    private func rebuild() {
        guard let look, bounds.width > 0 else { return }
        if let builtFor, builtFor.look == look, builtFor.width == bounds.width { return }
        let old = builtFor
        builtFor = (look, bounds.width)
        if let old, old.width == bounds.width, old.look.layout == look.layout, old.look.page == look.page,
           old.look.metrics == look.metrics {
            // Only the capitals or the return key changed.
            for cap in caps { dress(cap, look) }
            return
        }
        caps.forEach { $0.removeFromSuperview() }
        caps = []
        let gap = Self.columnGap
        let metrics = look.metrics
        let unit = (bounds.width - 2 * Self.side - 9 * gap) / 10
        let special = unit * 1.35
        func y(_ row: Int) -> CGFloat { LetterMetrics.margin + CGFloat(row) * (metrics.keyHeight + metrics.rowGap) }
        func add(_ kind: KeyCap.Kind, _ x: CGFloat, _ row: Int, _ width: CGFloat) {
            let cap = KeyCap(kind: kind, fontSize: metrics.fontSize)
            cap.frame = CGRect(x: x, y: y(row), width: width, height: metrics.keyHeight)
            cap.onActivate = { [weak self, weak cap] in cap.map { self?.activate($0) } }
            dress(cap, look)
            addSubview(cap)
            caps.append(cap)
        }
        for (row, keys) in look.layout.rows(look.page, currency: typing.currency).enumerated() {
            var width = unit
            if row == 2 {
                add(look.page == .letters ? .shift : .page(look.page == .numbers ? .symbols : .numbers), Self.side, row, special)
                if look.page != .letters {
                    let room = bounds.width - 2 * (Self.side + special + 2 * gap)
                    width = (room - CGFloat(keys.count - 1) * gap) / CGFloat(keys.count)
                }
            }
            var x = (bounds.width - CGFloat(keys.count) * width - CGFloat(keys.count - 1) * gap) / 2
            for key in keys {
                add(.text(key), x, row, width)
                x += width + gap
            }
            if row == 2 { add(.delete, bounds.width - Self.side - special, row, special) }
        }
        let wide = unit * 2.5
        add(.page(look.page == .letters ? .numbers : .letters), Self.side, 3, wide)
        add(.space, Self.side + wide + gap, 3, bounds.width - 2 * (Self.side + wide + gap))
        add(.newLine, bounds.width - Self.side - wide, 3, wide)
    }

    private func dress(_ cap: KeyCap, _ look: Look) {
        switch cap.kind {
        case .text(let key): cap.show(text: typing.cased(key), name: nil)
        case .shift:
            let symbol = switch look.shift {
            case .off: "shift"
            case .on: "shift.fill"
            case .locked: "capslock.fill"
            }
            cap.show(symbol: symbol, name: look.shift == .locked ? "Caps lock" : "Shift")
            cap.isOn = look.shift != .off
        case .delete: cap.show(symbol: "delete.left", name: "Delete")
        case .page(let page):
            switch page {
            case .letters: cap.show(text: "ABC", name: "Letters")
            case .numbers: cap.show(text: "123", name: "Numbers")
            case .symbols: cap.show(text: "#+=", name: "Symbols")
            }
        case .space: cap.show(text: "space", name: "Space")
        case .newLine:
            if let title = look.returnTitle { cap.show(text: title, name: title) } else { cap.show(symbol: "return", name: "Return") }
            cap.isMain = look.returnTitle != nil
        }
    }

    private func nearest(to point: CGPoint) -> KeyCap? {
        func distance(_ frame: CGRect) -> CGFloat {
            let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
            let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
            return dx * dx + dy * dy
        }
        return caps.min { distance($0.frame) < distance($1.frame) }
    }

    // MARK: Fingers

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            // The next finger is down before the last one is up: the earlier key comes first.
            for (_, press) in presses where press.menu == nil && !press.movesCursor {
                switch press.cap.kind {
                case .text, .space: finish(press)
                default: break
                }
            }
            let point = touch.location(in: self)
            guard let cap = nearest(to: point) else { continue }
            UIDevice.current.playInputClick()
            let press = Press(cap: cap, x: point.x)
            switch cap.kind {
            case .shift:
                typing.tapShift()
                follow()
                continue
            case .page(let page):
                typing.show(page)
                follow()
                continue
            case .text: hold(press)
            case .space:
                cap.isPressed = true
                press.timer = after(.milliseconds(400)) { [weak self, weak press] in
                    guard let self, let press else { return }
                    press.movesCursor = true
                    self.setLettersHidden(true)
                }
            case .delete:
                cap.isPressed = true
                delete()
                press.timer = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(450))
                    var count = 0
                    while !Task.isCancelled, let self {
                        count += 1
                        // After a while, whole words.
                        if count > 20 { self.typing.deleteWord() } else { self.typing.delete() }
                        self.follow()
                        try? await Task.sleep(for: .milliseconds(count > 20 ? 250 : 80))
                    }
                }
            case .newLine: cap.isPressed = true
            }
            presses.append((touch, press))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let press = press(of: touch) else { continue }
            let point = touch.location(in: self)
            if let menu = press.menu {
                menu.choose(at: convert(point, to: menu).x)
            } else if press.movesCursor {
                let steps = Int((point.x - press.x) / 9)
                if steps != 0 {
                    typing.moveCursor(by: steps)
                    press.x += CGFloat(steps) * 9
                }
            } else if case .text = press.cap.kind, !press.cap.frame.insetBy(dx: -8, dy: -10).contains(point),
                      let cap = nearest(to: point), cap !== press.cap, case .text = cap.kind {
                // The finger slid to another key before it was lifted.
                release(press)
                press.cap = cap
                hold(press)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            if let press = press(of: touch) { finish(press) }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { if let press = press(of: touch) { drop(press) } }
    }

    private func press(of touch: UITouch) -> Press? { presses.first { $0.touch === touch }?.press }

    /// Shows the key as pressed, and its alternatives after a moment.
    private func hold(_ press: Press) {
        guard case .text(let key) = press.cap.kind else { return }
        press.cap.isPressed = true
        if look?.metrics.showsBubble == true {
            let bubble = Bubble(text: typing.cased(key), over: press.cap.frame, in: bounds.width)
            addSubview(bubble)
            press.bubble = bubble
        }
        let alternatives = KeyAlternatives.of(key)
        guard !alternatives.isEmpty else { return }
        press.timer = after(.milliseconds(400)) { [weak self, weak press] in
            guard let self, let press else { return }
            press.bubble?.removeFromSuperview()
            press.bubble = nil
            let menu = AlternativesMenu(alternatives.map(self.typing.cased), over: press.cap.frame, in: self.bounds.width)
            self.addSubview(menu)
            press.menu = menu
        }
    }

    /// The finger is up, or the next key was hit: types the key.
    private func finish(_ press: Press) {
        let chosen = press.menu?.chosen
        let movedCursor = press.movesCursor
        drop(press)
        switch press.cap.kind {
        case .text(let key): typing.type(chosen ?? typing.cased(key))
        case .space: if !movedCursor { typing.space() }
        case .newLine: typing.newLine()
        case .shift, .page, .delete: break
        }
        follow()
    }

    private func drop(_ press: Press) {
        release(press)
        presses.removeAll { $0.press === press }
    }

    private func dropAll() { for (_, press) in presses { drop(press) } }

    private func release(_ press: Press) {
        press.timer?.cancel()
        press.timer = nil
        press.bubble?.removeFromSuperview()
        press.bubble = nil
        press.menu?.removeFromSuperview()
        press.menu = nil
        press.cap.isPressed = false
        if press.movesCursor { setLettersHidden(false) }
        press.movesCursor = false
    }

    private func delete() {
        typing.delete()
        follow()
    }

    /// VoiceOver's double tap.
    private func activate(_ cap: KeyCap) {
        switch cap.kind {
        case .shift: typing.tapShift()
        case .page(let page): typing.show(page)
        case .delete: typing.delete()
        case .text(let key): typing.type(typing.cased(key))
        case .space: typing.space()
        case .newLine: typing.newLine()
        }
        follow()
    }

    /// Blank keys say that the space bar now moves the cursor.
    private func setLettersHidden(_ hidden: Bool) {
        UIView.animate(withDuration: 0.15) { for cap in self.caps { cap.isBlank = hidden } }
    }

    private func after(_ delay: Duration, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { action() }
        }
    }
}

// MARK: - Drawing

/// One key.
private final class KeyCap: UIView {
    enum Kind: Equatable { case text(String), shift, delete, page(LetterPage), space, newLine }

    let kind: Kind
    var onActivate: () -> Void = {}
    var isPressed = false { didSet { color() } }
    /// Shift is on.
    var isOn = false { didSet { color() } }
    /// The return key does something, such as a search.
    var isMain = false { didSet { color() } }
    var isBlank = false { didSet { label.alpha = isBlank ? 0 : 1; image.alpha = isBlank ? 0 : 1 } }
    private let label = UILabel()
    private let image = UIImageView()
    private let fontSize: CGFloat

    init(kind: Kind, fontSize: CGFloat) {
        self.kind = kind
        self.fontSize = fontSize
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        image.contentMode = .center
        image.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        addSubview(label)
        addSubview(image)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        color()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(text: String, name: String?) {
        var size = fontSize
        if name != nil { size = 16 }
        label.font = .systemFont(ofSize: size)
        label.text = text
        image.image = nil
        accessibilityLabel = name ?? text
    }

    func show(symbol: String, name: String) {
        label.text = nil
        image.image = UIImage(systemName: symbol)
        accessibilityLabel = name
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0)
        image.frame = bounds
    }

    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }

    private var isLetter: Bool {
        switch kind {
        case .text, .space: true
        default: false
        }
    }

    private func color() {
        let ink = UIColor(Ink.background)
        if isMain {
            backgroundColor = UIColor(Ink.honey).withAlphaComponent(isPressed ? 0.7 : 1)
        } else if isOn {
            backgroundColor = .white
        } else {
            backgroundColor = isLetter != isPressed ? KeyColor.letter : KeyColor.special
        }
        label.textColor = isMain ? ink : .label
        image.tintColor = isMain || isOn ? ink : .label
    }
}

private enum KeyColor {
    static let letter = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.28) : .white }
    static let special = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.13) : UIColor(white: 0, alpha: 0.13) }
    /// Not see-through, since it covers other keys.
    static let raised = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
}

private class RaisedView: UIView {
    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backgroundColor = KeyColor.raised
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 5
        layer.shadowOffset = CGSize(width: 0, height: 1)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    static let height: CGFloat = 46

    /// Above the key and inside the keyboard, which cannot draw outside itself.
    func place(width: CGFloat, startingAt x: CGFloat, over key: CGRect, in total: CGFloat) {
        frame = CGRect(
            x: min(max(x, 2), max(2, total - width - 2)), y: key.minY - Self.height - 4, width: width, height: Self.height
        )
    }
}

/// The pressed letter, above the finger.
private final class Bubble: RaisedView {
    init(text: String, over key: CGRect, in total: CGFloat) {
        super.init()
        let width = max(key.width + 14, 44)
        place(width: width, startingAt: key.midX - width / 2, over: key, in: total)
        let label = UILabel(frame: bounds)
        label.text = text
        label.font = .systemFont(ofSize: 30)
        label.textAlignment = .center
        addSubview(label)
    }
}

/// The accents of a letter. The finger slides along to choose; the first one is under it.
private final class AlternativesMenu: RaisedView {
    private let labels: [UILabel]
    private let options: [String]
    private var index: Int
    private let width: CGFloat
    private static let inset: CGFloat = 5

    var chosen: String { options[index] }

    init(_ alternatives: [String], over key: CGRect, in total: CGFloat) {
        // Opens toward the middle, so a key on the right lists its options from right to left.
        let opensLeft = key.midX > total / 2
        options = opensLeft ? alternatives.reversed() : alternatives
        index = opensLeft ? alternatives.count - 1 : 0
        width = min(max(min(key.width, 48), 36), (total - 14) / CGFloat(alternatives.count))
        labels = options.map { _ in UILabel() }
        super.init()
        let whole = CGFloat(options.count) * width + 2 * Self.inset
        let start = opensLeft ? key.midX + width / 2 + Self.inset - whole : key.midX - width / 2 - Self.inset
        place(width: whole, startingAt: start, over: key, in: total)
        for (position, label) in labels.enumerated() {
            label.frame = CGRect(x: Self.inset + CGFloat(position) * width, y: 4, width: width, height: Self.height - 8)
            label.text = options[position]
            label.font = .systemFont(ofSize: 24)
            label.textAlignment = .center
            label.layer.cornerRadius = 7
            label.layer.masksToBounds = true
            addSubview(label)
        }
        color()
    }

    func choose(at x: CGFloat) {
        let position = min(max(Int((x - Self.inset) / width), 0), options.count - 1)
        guard position != index else { return }
        index = position
        color()
    }

    private func color() {
        for (position, label) in labels.enumerated() {
            label.backgroundColor = position == index ? UIColor(Ink.honey) : .clear
            label.textColor = position == index ? UIColor(Ink.background) : .label
        }
    }
}

/// Lets keys click, when the user has turned keyboard clicks on.
extension UIInputView: @retroactive UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}
