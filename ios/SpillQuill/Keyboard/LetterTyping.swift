import Observation
import UIKit

/// Types into the app the keyboard is open in: capitals, pages of keys, and the last word. Nothing is kept or sent.
@MainActor
@Observable
final class LetterTyping {
    enum Shift { case off, on, locked }

    private(set) var shift = Shift.off
    private(set) var page = LetterPage.letters
    /// What the return key does in this field, such as "Search". Nil for a new line.
    private(set) var returnTitle: String?
    var layout = LetterLayout.qwerty
    @ObservationIgnored let currency: String
    @ObservationIgnored private let proxy: () -> (any UITextDocumentProxy)?
    @ObservationIgnored private var lastShiftTap: ContinuousClock.Instant?
    @ObservationIgnored private var lastSpace: ContinuousClock.Instant?
    @ObservationIgnored private var context: String?
    @ObservationIgnored private var fieldType: UIKeyboardType?

    init(proxy: @escaping () -> (any UITextDocumentProxy)?) {
        self.proxy = proxy
        let local = Locale.current.currencySymbol ?? ""
        currency = LetterLayout.currencies.contains(local) ? local : "€"
    }

    /// The keyboard opened, maybe in another field.
    func begin() {
        fieldType = nil
        shift = .off
        contextChanged()
    }

    /// The text or the cursor changed, here or in the app.
    func contextChanged() {
        guard let proxy = proxy() else { return }
        let type = proxy.keyboardType ?? .default
        let isNewField = type != fieldType
        if isNewField {
            fieldType = type
            page = [.numberPad, .decimalPad, .phonePad, .numbersAndPunctuation, .asciiCapableNumberPad].contains(type)
                ? .numbers : .letters
        }
        returnTitle = Self.title(of: proxy.returnKeyType ?? .default)
        // iOS also reports our own typing, a moment later. Shift may have been tapped since.
        let before = proxy.documentContextBeforeInput
        if isNewField || before != context { updateShift(after: before) }
    }

    func cased(_ key: String) -> String { shift == .off ? key : Typing.capital(key) }

    func type(_ text: String) {
        lastSpace = nil
        proxy()?.insertText(text)
        // As on Apple's keyboard: an apostrophe is followed by a letter.
        if text == "'", page != .letters { page = .letters }
        typed()
    }

    func space() {
        guard let proxy = proxy() else { return }
        if let lastSpace, lastSpace.duration(to: .now) < .seconds(0.7),
           Typing.spaceEndsSentence(after: proxy.documentContextBeforeInput) {
            proxy.deleteBackward()
            proxy.insertText(". ")
            self.lastSpace = nil
        } else {
            proxy.insertText(" ")
            lastSpace = .now
        }
        page = .letters
        typed()
    }

    func newLine() {
        lastSpace = nil
        proxy()?.insertText("\n")
        page = .letters
        typed()
    }

    func delete() {
        lastSpace = nil
        proxy()?.deleteBackward()
        typed()
    }

    func deleteWord() {
        guard let proxy = proxy() else { return }
        for _ in 0..<Typing.lastWordLength(in: proxy.documentContextBeforeInput) { proxy.deleteBackward() }
        typed()
    }

    func moveCursor(by characters: Int) {
        lastSpace = nil
        proxy()?.adjustTextPosition(byCharacterOffset: characters)
    }

    func show(_ page: LetterPage) { self.page = page }

    /// One tap for one capital, two quick taps to stay in capitals.
    func tapShift() {
        let isDouble = lastShiftTap.map { $0.duration(to: .now) < .seconds(0.3) } ?? false
        lastShiftTap = isDouble ? nil : .now
        if isDouble { shift = .locked } else { shift = shift == .off ? .on : .off }
    }

    private func typed() { updateShift(after: proxy()?.documentContextBeforeInput) }

    private func updateShift(after before: String?) {
        context = before
        guard shift != .locked else { return }
        let isAddress = [.emailAddress, .URL].contains(fieldType)
        let capitals: Typing.Capitals = switch isAddress ? .none : proxy()?.autocapitalizationType ?? .sentences {
        case .none: .none
        case .words: .words
        case .allCharacters: .all
        default: .sentences
        }
        shift = Typing.startsWithCapital(after: before, capitals) ? .on : .off
    }

    private static func title(of type: UIReturnKeyType) -> String? {
        switch type {
        case .go: "Go"
        case .search, .google, .yahoo: "Search"
        case .send: "Send"
        case .next: "Next"
        case .done: "Done"
        case .join: "Join"
        case .route: "Route"
        case .continue: "Continue"
        default: nil
        }
    }
}
