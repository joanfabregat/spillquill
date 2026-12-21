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
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.refresh()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        model.dictation.cancel()
        model.panel = .none
    }

    /// Grows upward for a panel, and back to one row when it closes.
    func resize(to value: CGFloat) {
        guard let height, height.constant != value else { return }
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

    static let rowHeight: CGFloat = 56
    static let padding: CGFloat = 8

    var panel = Panel.none { didSet { keyboard?.resize(to: height) } }
    private(set) var dictation: Dictation
    private(set) var services: Services
    private(set) var hasFullAccess = true
    @ObservationIgnored let recorder: any AudioRecorder
    @ObservationIgnored private weak var keyboard: KeyboardViewController?

    init(keyboard: KeyboardViewController) {
        self.keyboard = keyboard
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

    var height: CGFloat {
        let row = Self.rowHeight + 2 * Self.padding
        switch panel {
        case .none: return row
        case .recents: return row + 46 + CGFloat(max(recents.count, 1)) * 50
        case .help: return row + 46 + 3 * 44
        case .engine: return row + 46 + 58 + 3 * 44
        }
    }

    /// The app may have changed the settings or added texts since the keyboard was last open.
    func refresh() {
        hasFullAccess = keyboard?.hasFullAccess ?? false
        guard !dictation.isBusy else { return }
        services = Services()
        dictation = Dictation(services: services, recorder: recorder)
        connect()
    }

    func toggle(_ panel: Panel) { self.panel = self.panel == panel ? .none : panel }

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
