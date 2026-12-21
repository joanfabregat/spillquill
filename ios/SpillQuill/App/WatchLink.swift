import Foundation
import WatchConnectivity

/// Hands the Apple Watch what it needs to dictate on its own, again whenever it changes, and saves the texts that
/// the Watch dictated in History and Statistics.
@MainActor
final class WatchLink: NSObject {
    private let services: @MainActor () -> Services
    /// What the Watch was last given, so that the same is not sent twice.
    private var sent: WatchSetup?
    private var waiting: Task<Void, Never>?
    nonisolated(unsafe) private var observer: (any NSObjectProtocol)?

    init(services: @escaping @MainActor () -> Services) {
        self.services = services
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        // Choosing an engine, saving a key and every setting go through the app group's defaults.
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.sendSoon() }
        }
    }

    /// Several changes in a row make one message.
    func sendSoon() {
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.send()
        }
    }

    func send() {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isPaired,
              session.isWatchAppInstalled else { return }
        let services = services()
        let settings = services.settings
        // The app's online engine, even while the app itself uses Parakeet.
        let engine = services.appOnline.current
        let key = engine.flatMap { try? services.keyStores[$0]?.read() }
        let setup = WatchSetup(
            engine: engine, key: key, microsoftEndpoint: settings.microsoftEndpoint, languages: settings.languages,
            vocabulary: settings.vocabulary, replacements: settings.replacements,
            leavesOutFillers: settings.leavesOutFillers
        )
        guard setup != sent, let data = try? JSONEncoder().encode(setup) else { return }
        do {
            try session.updateApplicationContext([WatchMessage.setup: data])
            sent = setup
        } catch {
            // The Watch keeps what it had; the next change or the next launch tries again.
        }
    }

    /// A text the Watch dictated, perhaps long ago, while the two were apart.
    private func save(_ data: Data, seconds: Double) {
        guard let received = try? JSONDecoder().decode(Transcript.self, from: data) else { return }
        let services = services()
        guard !services.history.transcripts.contains(where: { $0.id == received.id }) else { return }
        let transcript = Transcript(
            id: received.id, parts: received.pieces, createdAt: received.createdAt, vendor: received.vendor,
            device: .watch
        )
        try? services.history.add(transcript)
        if let vendor = transcript.vendor {
            try? services.usage.add(
                words: UsageStore.words(in: transcript.text), seconds: seconds, vendor: vendor, at: transcript.createdAt
            )
        }
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?
    ) {
        Task { @MainActor in self.send() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        // Installing the Watch app, or pairing another Watch, needs everything again.
        Task { @MainActor in
            self.sent = nil
            self.send()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Another Watch was chosen in the Watch app.
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchMessage.transcript] as? Data else { return }
        let seconds = userInfo[WatchMessage.seconds] as? Double ?? 0
        Task { @MainActor in self.save(data, seconds: seconds) }
    }
}
