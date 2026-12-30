import AppKit
import ParakeetCore
import SpillQuillCore

/// Creates the parts of the app and connects them.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: DictationController?
    private var output: (any TextOutput)?
    private var statusItem: StatusItemController?
    private var mainWindow: MainWindow?
    private var settingsWindow: SettingsWindow?
    private var windowModel: WindowModel?
    /// Only while it is open.
    private var setupWindow: SetupWindow?
    private var shortcut: GlobalShortcut?
    private var microphone: MicrophoneChoice?
    private var sync: SettingsSync?
    private var keySync: KeySync?
    private var updates: Updates?
    private var relaunchGate: RelaunchGate?
    private var connectivity: ConnectivityMonitor?
    private var sleepObserver: (any NSObjectProtocol)?
    private var permissionObserver: (any NSObjectProtocol)?
    private var activity: (any NSObjectProtocol)?
    private var cleanup: Timer?
    private var hasExplainedAccessibility = false
    private let alerts = Alerts()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let other = AppIdentity.olderInstance() {
            other.activate()
            return NSApp.terminate(nil)
        }
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = MainMenu.make(target: self, settings: #selector(openSettings), quit: #selector(quit))
        build()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        permissionsMayHaveChanged()
    }

    /// Opening the app again is the way back in if its icon does not fit in the menu bar.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openMainWindow()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let mayQuit = relaunchGate?.allowsQuitting { NSApp.terminate(nil) } ?? true
        return mayQuit ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.prepareToQuit()
        output?.restoreNow()
    }

    private func openMainWindow() {
        if let setupWindow { setupWindow.show() } else { mainWindow?.show() }
    }

    /// Command-Q. The menu bar has its own Quit, which does not ask.
    @objc private func quit() {
        if let settingsWindow, settingsWindow.isKey {
            settingsWindow.askToCloseOrQuit()
        } else if let mainWindow, mainWindow.isOpen {
            mainWindow.askToCloseOrQuit()
        } else if let settingsWindow, settingsWindow.isOpen {
            settingsWindow.askToCloseOrQuit()
        } else {
            NSApp.terminate(nil)
        }
    }

    @objc private func openSettings() {
        settingsWindow?.show()
    }

    /// The Globe key only starts working once Accessibility is allowed, which happens outside the app.
    private func permissionsMayHaveChanged() {
        settingsWindow?.refresh()
        microphone?.refresh()
        setupWindow?.refresh()
        shortcut?.activate()
        if shortcut?.errorMessage == nil { controller?.clearProblem(fixedBy: .shortcutSettings) }
    }

    private func build() {
        let directory = AppIdentity.dataDirectory
        let settings = AppSettings()
        let cloud = ICloudStore()
        let sync = cloud.map { SettingsSync(settings: settings, cloud: $0) }
        let keychain = KeychainAPIKeyStore.Keychain.fromSignature
        let keyStores = Dictionary(uniqueKeysWithValues: Vendor.online.map {
            ($0, KeychainAPIKeyStore(
                service: AppIdentity.identifier, vendor: $0, keychain: keychain, syncs: KeySync.syncs(suiteName: nil)
            ))
        })
        let keySync = sync.map { sync in
            KeySync(stores: keyStores, settings: settings, engines: cloud, settingsSyncIsOn: { [weak sync] in sync?.isOn ?? false })
        }
        let models = directory.appending(path: "Models", directoryHint: .isDirectory)
        let engine = ParakeetEngine(directory: models)
        let correctionEngine = makeCorrectionEngine(directory: models)
        let corrections = correctionEngine.map { CorrectionModel(engine: $0, settings: settings) }
        let vendors = VendorChoice(ready: readyVendors(keyStores: keyStores, settings: settings, engine: engine))
        let fallback = ParakeetFallback(choice: vendors)
        let parakeet = ParakeetEngine.isSupported
            ? ParakeetModel(
                engine: engine, choice: vendors, styles: StyleChoice(runner: engine.runner, defaults: .standard),
                standsIn: { fallback.isActive }
            ) : nil
        let transcribers = makeTranscribers(keyStores: keyStores, settings: settings, engine: engine)
        let history = HistoryStore(
            directory: directory.appending(path: "History", directoryHint: .isDirectory),
            limit: HistoryForm.savedLimit(in: .standard)
        )
        let recordings = RecordingStore(
            directory: directory.appending(path: "Recordings", directoryHint: .isDirectory)
        )
        let usage = UsageStore(directory: directory.appending(path: "Statistics", directoryHint: .isDirectory))
        let hotKeys = SystemHotKeys()
        let shortcut = GlobalShortcut(defaults: .standard, hotKeys: hotKeys)
        let microphone = MicrophoneChoice(defaults: .standard, microphones: SystemMicrophones())
        let output = Edition.makeOutput(settings: settings)
        let controller = DictationController(services: .init(
            recordingFormat: { vendors.current?.recordingFormat },
            microphone: SystemMicrophone(),
            recorder: AudioRecorder(microphone: microphone),
            recordings: recordings,
            processor: DictationProcessor(
                transcriber: ChosenVendorTranscriber(choice: vendors, transcribers: transcribers, fallback: fallback),
                settings: settings, history: history, recordings: recordings, usage: usage,
                vendor: { vendors.current }, corrector: correctionEngine.map { TextCorrector(model: $0) }
            ),
            output: output,
            cancelKey: EscapeKey(hotKeys: hotKeys),
            beep: { NSSound.beep() },
            vendor: { vendors.current },
            isOffline: { fallback.isActive },
            append: { try history.append($0, to: $1) }
        ))
        parakeet?.onReady = { [weak controller] in controller?.clearProblem(fixedBy: .vendorSettings) }
        let select: @MainActor (Vendor) -> Void = { [weak controller] in
            vendors.select($0)
            parakeet?.selectionChanged()
            controller?.clearProblem(fixedBy: .vendorSettings)
        }
        let apiKeys = Vendor.online.map { vendor in
            APIKeyModel(
                vendor: vendor, store: keyStores[vendor]!,
                endpoint: vendor == .microsoft ? settings.microsoftEndpoint : "",
                test: { key, endpoint in
                    switch vendor {
                    case .openAI: try await OpenAITranscriber.test(key: key)
                    case .microsoft: try await MicrosoftTranscriber.test(key: key, endpoint: endpoint)
                    case .google: try await GeminiTranscriber.test(key: key)
                    case .parakeet: break
                    }
                },
                onSave: { [weak controller] endpoint in
                    if vendor == .microsoft { settings.setMicrosoftEndpoint(endpoint) }
                    vendors.add(vendor)
                    controller?.clearProblem(fixedBy: .vendorSettings)
                    keySync?.saved(vendor)
                },
                onRemove: {
                    vendors.remove(vendor)
                    keySync?.removed(vendor)
                    parakeet?.selectionChanged()
                },
                syncsKeys: { keySync?.isSyncing ?? false }
            )
        }
        let relaunchGate = RelaunchGate(isDictating: { [weak controller] in (controller?.state ?? .idle) != .idle })
        let updates = Edition.makeUpdates(gate: relaunchGate)
        let vendorSetup = VendorSetup(settings: settings, choice: vendors, apiKeys: apiKeys, parakeet: parakeet)
        // Left by versions that could count launches.
        UserDefaults.standard.removeObject(forKey: "countsLaunches")
        let icons = MenuBarIconChoice()
        let historyForm = HistoryForm(history: history)
        let settingsWindow = SettingsWindow(
            settings: settings, history: historyForm, shortcut: shortcut, vendors: vendorSetup, corrections: corrections,
            sync: sync, keySync: keySync, icons: icons, updates: updates, microphone: microphone, system: SystemStatus(),
            selectVendor: select, fix: { [weak self] in self?.fix($0) }
        )
        let windowModel = WindowModel(
            toggle: { [weak controller] in controller?.toggle(into: $0) },
            cancelRecording: { [weak controller] in controller?.cancel() },
            cancelTranscribing: { [weak controller] in controller?.cancelTranscription() },
            useOriginal: { [weak controller] in controller?.useOriginal() },
            level: { [weak controller] in controller?.inputLevel ?? 0 },
            openSettings: { settingsWindow.show() }
        )
        let mainWindow = MainWindow(
            model: windowModel,
            transcripts: TranscriptsModel(
                history: history, recordings: recordings,
                copy: { output.copy($0) },
                retry: { [weak controller] in controller?.retry($0) },
                discard: { [weak self] in self?.confirmDiscard($0) }
            ),
            statistics: StatisticsModel(usage: usage), history: historyForm, shortcut: shortcut
        )
        let aboutWindow = AboutWindow(updates: updates)
        let statusMenu = StatusMenu(
            controller: controller, history: history, usage: usage, recordings: recordings, shortcut: shortcut,
            microphone: microphone, vendors: vendors, fallback: fallback, updates: updates,
            actions: .init(
                copy: { output.copy($0) },
                selectVendor: select,
                discard: { [weak self] in self?.confirmDiscard($0) },
                fix: { [weak self] in self?.fix($0) },
                openWindow: { [weak self] in self?.openMainWindow() },
                openSettings: { settingsWindow.show() },
                openAbout: { aboutWindow.show() },
                quit: { NSApp.terminate(nil) }
            )
        )
        let statusItem = StatusItemController(
            controller: controller, statusMenu: statusMenu, icons: icons, updates: updates
        )

        controller.onChange = { [weak self, weak controller] in
            if let controller {
                windowModel.update(
                    state: controller.state, destination: controller.destination,
                    startedAt: controller.recordingStartedAt
                )
            }
            self?.statusItem?.update()
            self?.updateActivity()
            self?.relaunchGate?.dictationChanged()
        }
        updates?.onChange = { [weak self] in self?.statusItem?.update() }
        controller.onActionableProblem = { [weak self] in self?.explain($0) }
        fallback.onChange = { [weak self] in
            self?.statusItem?.update()
            // Loaded ahead, so that the first dictation without a connection does not wait for it.
            parakeet?.selectionChanged()
        }
        connectivity = ConnectivityMonitor { fallback.isOnline = $0 }
        let gesture = PressGesture(actions: .init(
            isRecording: { [weak controller] in controller?.state == .recording },
            start: { [weak controller] in controller?.start() },
            stop: { [weak controller] in controller?.stop() },
            cancel: { [weak controller] in controller?.cancel() }
        ))
        shortcut.handlers = HotKeyHandlers(
            press: { gesture.press() }, release: { gesture.release() }, interrupt: { gesture.interrupt() }
        )
        self.shortcut = shortcut
        self.microphone = microphone
        if Edition.usesAccessibility {
            permissionObserver = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    // The notification comes slightly before the new permission takes effect.
                    try? await Task.sleep(for: .milliseconds(500))
                    self?.permissionsMayHaveChanged()
                }
            }
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak controller] _ in
            MainActor.assumeIsolated { controller?.macWillSleep() }
        }
        self.controller = controller
        self.output = output
        self.statusItem = statusItem
        self.mainWindow = mainWindow
        self.settingsWindow = settingsWindow
        self.windowModel = windowModel
        self.sync = sync
        self.keySync = keySync
        self.updates = updates
        self.relaunchGate = relaunchGate

        controller.discardExpiredRecordings()
        cleanup = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak controller] _ in
            MainActor.assumeIsolated { controller?.discardExpiredRecordings() }
        }

        sync?.start()
        keySync?.start()
        updates?.start()
        shortcut.activate()
        if let message = shortcut.errorMessage { controller.report(.shortcut(message)) }
        if vendors.ready.isEmpty {
            let setupWindow = SetupWindow(
                vendors: vendorSetup, shortcut: shortcut, microphone: microphone, selectVendor: select,
                fix: { [weak self] in self?.fix($0) }, onClose: { [weak self] in
                    // Later, because the window is still busy closing.
                    Task { self?.setupWindow = nil }
                }
            )
            self.setupWindow = setupWindow
            setupWindow.show()
        }

        if vendors.current == .parakeet { parakeet?.selectionChanged() }
        corrections?.start()
        if let vendor = vendors.current, let keyStore = keyStores[vendor] {
            // macOS may ask the user to allow this after an update. Better now than in the middle of a dictation.
            Task.detached { _ = try? keyStore.read() }
        }
    }

    private func readyVendors(
        keyStores: [Vendor: KeychainAPIKeyStore], settings: AppSettings, engine: ParakeetEngine
    ) -> Set<Vendor> {
        // The settings say so when the Keychain cannot be used.
        var ready = Set(keyStores.filter { (try? $0.value.hasKey()) == true }.keys)
        if settings.microsoftEndpoint.isEmpty { ready.remove(.microsoft) }
        if ParakeetEngine.isSupported, engine.isDownloaded { ready.insert(.parakeet) }
        return ready
    }

    /// Nil on Macs that cannot run it: Core AI is new in macOS 27, and the model needs Apple silicon.
    private func makeCorrectionEngine(directory: URL) -> (any LocalModel & TextCompleting)? {
        guard #available(macOS 27.2, *), ParakeetEngine.isSupported else { return nil }
        return CorrectionEngine(directory: directory)
    }

    private func makeTranscribers(
        keyStores: [Vendor: KeychainAPIKeyStore], settings: AppSettings, engine: ParakeetEngine
    ) -> [Vendor: any Transcribing] {
        [
            .openAI: OpenAITranscriber(keyStore: keyStores[.openAI]!),
            .microsoft: MicrosoftTranscriber(
                keyStore: keyStores[.microsoft]!, endpoint: { await settings.microsoftEndpoint }
            ),
            .google: GeminiTranscriber(keyStore: keyStores[.google]!),
            .parakeet: engine,
        ]
    }

    private func explain(_ problem: Problem) {
        if problem.remedy == .accessibilityPermission {
            // Working without this permission is a valid choice, so ask once and then only use the menu.
            guard !hasExplainedAccessibility else { return }
            hasExplainedAccessibility = true
        }
        alerts.show(problem) { [weak self] in self?.fix($0) }
    }

    private func fix(_ remedy: Problem.Remedy) {
        switch remedy {
        case .vendorSettings: settingsWindow?.show(.vendors)
        case .shortcutSettings: settingsWindow?.show(.dictation)
        case .microphonePermission: SystemSettings.openMicrophone()
        case .accessibilityPermission: Edition.requestAccessibility()
        }
    }

    private func confirmDiscard(_ recording: Recording) {
        let confirmed = alerts.confirm(
            title: "Discard this recording?",
            message: "The audio will be deleted and cannot be transcribed later.",
            button: "Discard"
        )
        if confirmed { controller?.discardFailedRecording(recording) }
    }

    /// Keeps macOS from slowing the app down, or going to sleep, in the middle of a dictation.
    private func updateActivity() {
        let isBusy = [.recording, .transcribing, .correcting].contains(controller?.state)
        if isBusy, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Dictation")
        } else if !isBusy, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }
}
