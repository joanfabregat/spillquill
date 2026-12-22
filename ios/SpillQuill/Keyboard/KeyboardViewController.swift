import SwiftUI
import UIKit

final class KeyboardViewController: UIInputViewController {
    private var height: NSLayoutConstraint?
    private lazy var model = KeyboardModel(keyboard: self)

    override func viewDidLoad() {
        super.viewDidLoad()
        // Clear, so that iOS's own keyboard gray shows, as above and below the row.
        view.backgroundColor = .clear
        if let web = model.recorder as? WebRecorder {
            // A page only records while it is in a window.
            view.addSubview(web.view)
        }
        let host = UIHostingController(rootView: KeyboardView(model: model))
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        let height = view.heightAnchor.constraint(equalToConstant: model.height)
        // Below required, because iOS sets its own height while the keyboard appears.
        height.priority = .defaultHigh
        self.height = height
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])
        host.didMove(toParent: self)
        hasDictationKey = model.canDictate
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.refresh()
        // iOS then leaves out its own microphone, next to the globe. It stays while ours cannot be used.
        hasDictationKey = model.canDictate
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        model.dictation.cancel()
        model.panel = .none
        model.closeLetters()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        // The iPad's floating keyboard is as narrow as an iPhone's.
        let metrics: LetterMetrics = isPad && view.bounds.width > 500 ? .pad
            : traitCollection.verticalSizeClass == .compact ? .landscape : .portrait
        // Only a change, or each layout would ask for another.
        if model.metrics != metrics { model.metrics = metrics }
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        model.typing.contextChanged()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        model.typing.contextChanged()
    }

    /// Grows upward for the letters or a panel, and back to one row when they close.
    func resize(to value: CGFloat, animated: Bool = true) {
        guard let height, height.constant != value else { return }
        guard animated else { return height.constant = value }
        UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseInOut) {
            height.constant = value
            self.view.superview?.layoutIfNeeded()
        }
    }

    func insert(_ text: String) {
        let before = textDocumentProxy.documentContextBeforeInput?.last
        let needsSpace = before.map { !$0.isWhitespace } ?? false
        textDocumentProxy.insertText((needsSpace ? " " : "") + text)
    }
}

@MainActor
@Observable
final class KeyboardModel {
    enum Panel: Equatable { case none, recents, help, engine }

    /// As low as a key can be and still be easy to hit.
    static let rowHeight: CGFloat = 44
    static let sidePadding: CGFloat = 8
    static let topPadding: CGFloat = 4
    /// The space between a panel and the row, and between a panel's title and its content.
    static let gap: CGFloat = 6
    static let panelHeader: CGFloat = 40

    var panel = Panel.none { didSet { keyboard?.resize(to: height) } }
    private(set) var dictation: Dictation
    private(set) var services: Services
    private(set) var hasFullAccess = true
    private(set) var letterMode = LetterMode.button
    /// Opened with the button. It closes with the keyboard.
    private var opensLetters = false
    let typing: LetterTyping
    /// Follows the size of the screen, not an action, so nothing moves.
    var metrics = LetterMetrics.portrait {
        didSet { keyboard?.resize(to: height, animated: false) }
    }
    @ObservationIgnored let recorder: any AudioRecorder
    @ObservationIgnored private weak var keyboard: KeyboardViewController?

    init(keyboard: KeyboardViewController) {
        self.keyboard = keyboard
        typing = LetterTyping { [weak keyboard] in keyboard?.textDocumentProxy }
        #if targetEnvironment(simulator)
        recorder = NativeRecorder()
        #else
        recorder = WebRecorder()
        #endif
        let services = Services()
        self.services = services
        dictation = Dictation(services: services, recorder: recorder)
        connect()
    }

    var needsGlobe: Bool { keyboard?.needsInputModeSwitchKey ?? false }
    var recents: [Transcript] { Array(services.history.transcripts.prefix(4)) }
    /// The keyboard needs an online engine with a key. Parakeet works only in the app.
    var hasEngine: Bool { services.vendors.current != nil }
    var canDictate: Bool { keyboard?.hasFullAccess == true && hasEngine }

    /// A panel takes the place of the letters while it is open.
    var showsLetters: Bool { panel == .none && (letterMode == .always || letterMode == .button && opensLetters) }

    var height: CGFloat {
        let row = Self.rowHeight + Self.topPadding
        let panelTop = Self.panelHeader + 2 * Self.gap
        switch panel {
        case .none: return row + (showsLetters ? metrics.height : 0)
        case .recents: return row + panelTop + CGFloat(max(recents.count, 1)) * 50
        case .help: return row + panelTop + 3 * 44
        case .engine: return row + panelTop + 58 + 3 * 44
        }
    }

    /// The app may have changed the settings or added texts since the keyboard was last open.
    func refresh() {
        hasFullAccess = keyboard?.hasFullAccess ?? false
        letterMode = .saved(in: services.defaults)
        typing.layout = .saved(in: services.defaults)
        typing.begin()
        keyboard?.resize(to: height, animated: false)
        guard !dictation.isBusy else { return }
        services = Services()
        dictation = Dictation(services: services, recorder: recorder)
        connect()
    }

    func toggle(_ panel: Panel) { self.panel = self.panel == panel ? .none : panel }

    func toggleLetters() {
        opensLetters = panel == .none ? !opensLetters : true
        panel = .none
    }

    func closeLetters() {
        opensLetters = false
        keyboard?.resize(to: height, animated: false)
    }

    func insertAgain(_ transcript: Transcript) {
        keyboard?.insert(transcript.text)
        panel = .none
    }

    func delete() { keyboard?.textDocumentProxy.deleteBackward() }
    func newLine() { keyboard?.textDocumentProxy.insertText("\n") }
    func nextKeyboard() { keyboard?.advanceToNextInputMode() }

    private func connect() {
        dictation.onText = { [weak self] in self?.keyboard?.insert($0.text) }
    }
}
