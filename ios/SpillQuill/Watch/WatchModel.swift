import AVFoundation
import Network
import WatchConnectivity
import WatchKit

/// The Watch on its own: it records, sends the audio straight to the online engine chosen in the iPhone app, keeps
/// its last texts, and hands each one to the iPhone whenever the two meet. The iPhone is needed once, for the engine,
/// its key and the settings.
@MainActor
@Observable
final class WatchModel {
    enum Phase: Equatable { case idle, recording, writing }

    enum Problem: Equatable {
        /// No engine or key from the iPhone yet.
        case notSetUp
        /// No connection. The recording waits and goes out by itself.
        case offline
        case microphone
        /// The engine refused or failed. The recording is kept for Try again.
        case failed(String)
    }

    private(set) var phase = Phase.idle
    var problem: Problem?
    /// The text just written, shown until Done.
    var shown: Transcript?
    private(set) var seconds = 0
    private(set) var level = 0.0
    /// The engine that writes the next text. Nil until the iPhone app hands one over.
    private(set) var engine: Vendor?
    private(set) var isSetUp = false

    let history: HistoryStore
    @ObservationIgnored private let recordings: RecordingStore
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let usage: UsageStore
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let keyStores: [Vendor: KeychainAPIKeyStore]
    @ObservationIgnored private var processor: DictationProcessor?
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var recording: Recording?
    /// The recording behind `Problem.failed`.
    private var failed: Recording?
    /// Recordings the engine refused. They are not sent again by themselves, and go an hour after the last try.
    /// Saved, so that a refused one is not sent again after the app quit.
    private var refused: Set<UUID>
    private static let refusedKey = "refused"
    /// How long a recording waits for a connection.
    static let keepsWaitingFor: TimeInterval = 24 * 60 * 60
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var isSendingWaiting = false
    @ObservationIgnored private let link = PhoneLink()
    @ObservationIgnored private let monitor = NWPathMonitor()

    private static let engineKey = "engine"
    /// The Watch keeps a short history of its own. The iPhone keeps them all, up to its own limit.
    private static let historyLimit = 25

    init() {
        let directory = URL.applicationSupportDirectory
        history = HistoryStore(directory: directory.appending(path: "History", directoryHint: .isDirectory), limit: Self.historyLimit)
        recordings = RecordingStore(directory: directory.appending(path: "Recordings", directoryHint: .isDirectory))
        usage = UsageStore(directory: directory.appending(path: "Statistics", directoryHint: .isDirectory))
        settings = AppSettings(defaults: defaults)
        keyStores = Dictionary(uniqueKeysWithValues: Vendor.online.map {
            ($0, KeychainAPIKeyStore(service: "com.joanfabregat.spillquill", vendor: $0))
        })
        engine = defaults.string(forKey: Self.engineKey).flatMap(Vendor.init(rawValue:))
        refused = Set((defaults.stringArray(forKey: Self.refusedKey) ?? []).compactMap(UUID.init(uuidString:)))
        discardExpired()
        rebuild()
        link.onSetup = { [weak self] setup in self?.adopt(setup) }
        link.start()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in self?.sendWaiting() }
        }
        monitor.start(queue: .main)
    }

    var hasFailed: Bool { failed != nil }

    /// Recordings that wait for a connection, oldest first.
    private var waitingRecordings: [Recording] {
        recordings.pending.filter { $0.id != failed?.id && !refused.contains($0.id) }.sorted { $0.createdAt < $1.createdAt }
    }

    var waiting: Int { waitingRecordings.count }

    // MARK: Dictating

    func record() {
        guard phase == .idle else { return }
        problem = nil
        shown = nil
        guard isSetUp, let engine else {
            problem = .notSetUp
            return
        }
        Task {
            if AVAudioApplication.shared.recordPermission == .undetermined {
                _ = await AVAudioApplication.requestRecordPermission()
            }
            guard AVAudioApplication.shared.recordPermission == .granted else {
                problem = .microphone
                return
            }
            do {
                try begin(for: engine)
            } catch {
                stopRecorder()
                if let recording { recordings.discard(recording) }
                recording = nil
                problem = .failed("The microphone could not be used.")
            }
        }
    }

    func stop() {
        guard phase == .recording, let recording else { return }
        stopRecorder()
        self.recording = nil
        WKInterfaceDevice.current().play(.stop)
        phase = .writing
        Task { await write(recording, showing: true) }
    }

    /// Stops without a text and deletes the audio.
    func cancel() {
        guard phase == .recording else { return }
        stopRecorder()
        if let recording { recordings.discard(recording) }
        recording = nil
        phase = .idle
    }

    func retry() {
        guard let failed else { return }
        self.failed = nil
        setRefused(failed, false)
        problem = nil
        phase = .writing
        Task { await write(failed, showing: true) }
    }

    func discardFailed() {
        if let failed {
            recordings.discard(failed)
            setRefused(failed, false)
        }
        failed = nil
        problem = nil
    }

    /// Deletes every recording that waits for a connection.
    func discardWaiting() {
        guard !isSendingWaiting else { return }
        waitingRecordings.forEach(recordings.discard)
    }

    /// Writes down what waited, oldest first, until the connection fails again.
    func sendWaiting() {
        discardExpired()
        guard !isSendingWaiting, isSetUp else { return }
        let queue = waitingRecordings
        guard !queue.isEmpty else { return }
        isSendingWaiting = true
        Task {
            defer { isSendingWaiting = false }
            for recording in queue {
                guard await write(recording, showing: false) else { return }
            }
        }
    }

    private func begin(for engine: Vendor) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default)
        try session.setActive(true)
        // AAC, which OpenAI and Google read as it is. Microsoft's copy is converted to Opus before it is sent.
        let recording = try recordings.makeRecording(.m4a)
        self.recording = recording
        let recorder = try AVAudioRecorder(url: recording.url, settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 24_000.0, AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000,
        ])
        recorder.isMeteringEnabled = true
        guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
        self.recorder = recorder
        seconds = 0
        phase = .recording
        WKInterfaceDevice.current().play(.start)
        clock = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func tick() {
        guard let recorder else { return }
        recorder.updateMeters()
        let power = Double(recorder.averagePower(forChannel: 0))
        level = min(max((power + 50) / 35, 0), 1)
        seconds = Int(recorder.currentTime)
    }

    private func stopRecorder() {
        clock?.cancel()
        clock = nil
        recorder?.stop()
        recorder = nil
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// True when the text was written, false when the recording still waits.
    @discardableResult
    private func write(_ recording: Recording, showing: Bool) async -> Bool {
        guard let processor else {
            if showing { phase = .idle; problem = .notSetUp }
            return false
        }
        // Read before the processor deletes the audio.
        let length = RecordingFile.length(of: recording.url)
        do {
            let transcript = try await processor.process(recording)
            link.send(transcript, seconds: length)
            if showing {
                phase = .idle
                shown = transcript
                WKInterfaceDevice.current().play(.success)
                sendWaiting()
            } else {
                WKInterfaceDevice.current().play(.click)
            }
            return true
        } catch {
            let reason = (error as? VendorError)?.reason ?? error as? TranscriptionError
            let offline = reason.map(ParakeetFallback.isConnectivityProblem) ?? false
            // Without speech there is nothing to try again; a refused one is not sent again by itself.
            if reason == .noSpeech {
                recordings.discard(recording)
            } else if !offline {
                setRefused(recording, true)
            }
            guard showing else { return !offline }
            phase = .idle
            WKInterfaceDevice.current().play(.failure)
            if offline {
                problem = .offline
            } else {
                if reason != .noSpeech { failed = recording }
                problem = .failed(error.localizedDescription)
            }
            return false
        }
    }

    /// Deletes what was refused an hour ago, and what waited a day for a connection. The one on screen stays.
    private func discardExpired() {
        guard !isSendingWaiting else { return }
        let now = Date()
        recordings.discardExpired(now: now) { [refused, failed] in refused.contains($0.id) && $0.id != failed?.id }
        recordings.discard(olderThan: Self.keepsWaitingFor, now: now) { [failed] in $0.id != failed?.id }
        let pending = Set(recordings.pending.map(\.id))
        if !refused.isSubset(of: pending) {
            refused.formIntersection(pending)
            saveRefused()
        }
    }

    private func setRefused(_ recording: Recording, _ isRefused: Bool) {
        if isRefused { refused.insert(recording.id) } else { refused.remove(recording.id) }
        saveRefused()
    }

    private func saveRefused() {
        defaults.set(refused.map(\.uuidString), forKey: Self.refusedKey)
    }

    // MARK: Setup from the iPhone

    private func adopt(_ setup: WatchSetup) {
        for vendor in Vendor.online where vendor != setup.engine {
            try? keyStores[vendor]?.delete()
        }
        if let engine = setup.engine {
            if let key = setup.key, !key.isEmpty { try? keyStores[engine]?.save(key) } else { try? keyStores[engine]?.delete() }
        }
        engine = setup.engine
        defaults.set(setup.engine?.rawValue, forKey: Self.engineKey)
        settings.setMicrosoftEndpoint(setup.microsoftEndpoint)
        settings.apply(
            languages: setup.languages, vocabulary: setup.vocabulary, replacements: setup.replacements,
            leavesOutFillers: setup.leavesOutFillers
        )
        rebuild()
        if isSetUp, problem == .notSetUp { problem = nil }
        sendWaiting()
    }

    private func rebuild() {
        #if DEBUG
        // Simulator tests without a key: `-demoTranscriber` writes a fixed text, `-demoOffline` has no connection.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-demoTranscriber") || arguments.contains("-demoOffline") {
            let engine = Vendor.openAI
            self.engine = engine
            processor = DictationProcessor(
                transcriber: DemoTranscriber(offline: arguments.contains("-demoOffline")), settings: settings,
                history: history, recordings: recordings, usage: usage, vendor: { engine }
            )
            isSetUp = true
            return
        }
        #endif
        guard let engine, (try? keyStores[engine]?.hasKey()) == true,
              engine != .microsoft || !settings.microsoftEndpoint.isEmpty else {
            isSetUp = false
            processor = nil
            return
        }
        let transcribers: [Vendor: any Transcribing] = [
            .openAI: OpenAITranscriber(keyStore: keyStores[.openAI]!),
            .microsoft: MicrosoftTranscriber(keyStore: keyStores[.microsoft]!, endpoint: { [settings] in await settings.microsoftEndpoint }),
            .google: GeminiTranscriber(keyStore: keyStores[.google]!),
        ]
        // The one engine the iPhone handed over; kept apart from anything else in the defaults.
        let choice = VendorChoice(ready: [engine], defaults: UserDefaults(suiteName: "watch-engine") ?? .standard)
        choice.select(engine)
        processor = DictationProcessor(
            transcriber: ChosenVendorTranscriber(choice: choice, transcribers: transcribers), settings: settings,
            history: history, recordings: recordings, usage: usage, vendor: { engine }
        )
        isSetUp = true
    }
}

/// WatchConnectivity on the Watch: takes in the iPhone's setup, and hands each text to the iPhone, which may be
/// away for days. A text stays in the outbox, saved on the Watch, until WatchConnectivity says it was delivered,
/// so none is lost when the iPhone app is missing or the Watch app quits first.
@MainActor
final class PhoneLink: NSObject {
    var onSetup: ((WatchSetup) -> Void)?

    private struct Parcel: Codable {
        let id: UUID
        let transcript: Data
        let seconds: Double
    }

    private static let outboxKey = "outbox"
    private var outbox: [Parcel]

    override init() {
        let saved = UserDefaults.standard.data(forKey: Self.outboxKey)
        outbox = saved.flatMap { try? JSONDecoder().decode([Parcel].self, from: $0) } ?? []
    }

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ transcript: Transcript, seconds: Double) {
        guard let data = try? JSONEncoder().encode(transcript) else { return }
        outbox.append(Parcel(id: transcript.id, transcript: data, seconds: seconds))
        save()
        flush()
    }

    fileprivate func activated() {
        if let data = WCSession.default.receivedApplicationContext[WatchMessage.setup] as? Data {
            received(data)
        }
        flush()
    }

    fileprivate func received(_ data: Data) {
        guard let setup = try? JSONDecoder().decode(WatchSetup.self, from: data) else { return }
        onSetup?(setup)
    }

    fileprivate func delivered(_ id: String) {
        outbox.removeAll { $0.id.uuidString == id }
        save()
    }

    /// Hands WatchConnectivity what it does not already carry. It keeps its transfers across launches.
    fileprivate func flush() {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isCompanionAppInstalled,
              !outbox.isEmpty else { return }
        let carried = Set(session.outstandingUserInfoTransfers.compactMap { $0.userInfo[WatchMessage.id] as? String })
        for parcel in outbox where !carried.contains(parcel.id.uuidString) {
            session.transferUserInfo([
                WatchMessage.id: parcel.id.uuidString, WatchMessage.transcript: parcel.transcript,
                WatchMessage.seconds: parcel.seconds,
            ])
        }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(outbox), forKey: Self.outboxKey)
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?
    ) {
        Task { @MainActor in self.activated() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context[WatchMessage.setup] as? Data else { return }
        Task { @MainActor in self.received(data) }
    }

    nonisolated func session(_ session: WCSession, didFinish transfer: WCSessionUserInfoTransfer, error: (any Error)?) {
        guard let id = transfer.userInfo[WatchMessage.id] as? String else { return }
        // A failed one stays in the outbox, for the next time.
        Task { @MainActor in
            if error == nil { self.delivered(id) } else { self.flush() }
        }
    }

    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor in self.flush() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.flush() }
    }
}

#if DEBUG
/// Stands in for an engine in the simulator, where there is no key to use.
private struct DemoTranscriber: Transcribing {
    let offline: Bool

    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        try await Task.sleep(for: .seconds(1.5))
        if offline { throw TranscriptionError.noNetwork }
        let length = RecordingFile.length(of: url)
        return "A test from the Watch simulator, \(Int(length.rounded())) seconds long."
    }
}
#endif
