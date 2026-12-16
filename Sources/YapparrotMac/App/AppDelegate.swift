import AppKit
import YapparrotCore

/// Creates the parts of the app and connects them.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: DictationController?
    private var paster: Paster?
    private var statusItem: StatusItemController?
    private var settingsWindow: SettingsWindow?
    private var sleepObserver: (any NSObjectProtocol)?
    private var activity: (any NSObjectProtocol)?
    private var hasExplainedAccessibility = false
    private let alerts = Alerts()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let other = AppIdentity.olderInstance() {
            other.activate()
            return NSApp.terminate(nil)
        }
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = MainMenu.make(settingsTarget: self, settingsAction: #selector(openSettings))
        build()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        settingsWindow?.refresh()
    }

    /// Opening the app again is the way back in if its icon does not fit in the menu bar.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.prepareToQuit()
        paster?.restoreNow()
    }

    @objc func openSettings() {
        settingsWindow?.show()
    }

    private func build() {
        let directory = AppIdentity.dataDirectory
        let keyStore = KeychainAPIKeyStore(service: AppIdentity.identifier)
        let settings = AppSettings()
        let history = HistoryStore(directory: directory.appending(path: "History", directoryHint: .isDirectory))
        let recordings = RecordingStore(
            directory: directory.appending(path: "Recordings", directoryHint: .isDirectory)
        )
        let hotKeys = CarbonHotKeys()
        let shortcut = GlobalShortcut(defaults: .standard, hotKeys: hotKeys)
        let paster = Paster(pasteboard: .general, keyboard: SystemKeyboard())
        let controller = DictationController(services: .init(
            hasAPIKey: { try keyStore.read()?.isEmpty == false },
            microphone: SystemMicrophone(),
            recorder: AudioRecorder(),
            recordings: recordings,
            processor: DictationProcessor(
                transcriber: OpenAITranscriber(keyStore: keyStore),
                settings: settings, history: history, recordings: recordings
            ),
            output: paster,
            cancelKey: EscapeKey(hotKeys: hotKeys),
            beep: { NSSound.beep() }
        ))
        let apiKey = APIKeyModel(
            store: keyStore,
            test: { try await OpenAITranscriber.test(key: $0) },
            onSave: { [weak controller] in controller?.clearProblem(fixedBy: .openAISettings) }
        )
        let settingsWindow = SettingsWindow(
            settings: settings, history: history, shortcut: shortcut, apiKey: apiKey,
            fix: { [weak self] in self?.fix($0) }
        )
        let statusMenu = StatusMenu(
            controller: controller, history: history, recordings: recordings, shortcut: shortcut,
            actions: .init(
                copy: { paster.copy($0) },
                discard: { [weak self] in self?.confirmDiscard($0) },
                fix: { [weak self] in self?.fix($0) },
                openSettings: { [weak self] in self?.openSettings() },
                quit: { NSApp.terminate(nil) }
            )
        )
        let statusItem = StatusItemController(controller: controller, statusMenu: statusMenu)

        controller.onChange = { [weak self] in
            self?.statusItem?.update()
            self?.updateActivity()
        }
        controller.onActionableProblem = { [weak self] in self?.explain($0) }
        shortcut.action = { [weak controller] in controller?.toggle() }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak controller] _ in
            MainActor.assumeIsolated { controller?.macWillSleep() }
        }
        self.controller = controller
        self.paster = paster
        self.statusItem = statusItem
        self.settingsWindow = settingsWindow

        shortcut.activate()
        if let message = shortcut.errorMessage { controller.report(.shortcut(message)) }
        if !apiKey.hasSavedKey { settingsWindow.showWelcome() }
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
        case .openAISettings: settingsWindow?.show(.openAI)
        case .shortcutSettings: settingsWindow?.show(.general)
        case .microphonePermission: SystemSettings.openMicrophone()
        case .accessibilityPermission:
            // The request is what adds the app to the list. The system's own question may not appear a second
            // time, so open the list as well.
            SystemKeyboard.requestPermission()
            SystemSettings.openAccessibility()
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
        let isBusy = controller?.state == .recording || controller?.state == .transcribing
        if isBusy, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Dictation")
        } else if !isBusy, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }
}
