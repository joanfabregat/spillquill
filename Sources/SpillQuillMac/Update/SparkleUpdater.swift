#if FullEdition
import Foundation
import Sparkle

/// The only file that uses Sparkle, which downloads, verifies and installs updates.
///
/// Sparkle's own schedule is off (see scripts/bundle.sh), because it can open windows by itself. `Updates` asks
/// this class to look instead, which never shows anything. With automatic installs on, it also downloads what it
/// finds, and Sparkle installs that when SpillQuill quits.
@MainActor
final class SparkleUpdater: NSObject, UpdateInstalling, SPUUpdaterDelegate {
    var onResult: (@MainActor (UpdateResult) -> Void)?

    private let gate: RelaunchGate
    private let channels: Set<String>
    private var controller: SPUStandardUpdaterController?
    /// Installs a downloaded update right away, instead of when SpillQuill quits.
    private var installNow: (() -> Void)?

    /// Returns nil in builds without a public key, such as local ones. They could not verify an update.
    static func makeUpdates(gate: RelaunchGate) -> Updates? {
        guard
            Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil,
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            let updater = SparkleUpdater(gate: gate, channels: Updates.channels(for: version))
        else { return nil }
        return Updates(version: version, installer: updater, defaults: .standard)
    }

    private init?(gate: RelaunchGate, channels: Set<String>) {
        self.gate = gate
        self.channels = channels
        super.init()
        let controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil
        )
        do {
            try controller.updater.start()
        } catch {
            NSLog("Could not start the updater: \(error)")
            return nil
        }
        self.controller = controller
    }

    var isBusy: Bool { controller?.updater.sessionInProgress ?? true }
    func install() {
        if let installNow {
            self.installNow = nil
            installNow()
        } else {
            controller?.updater.checkForUpdates()
        }
    }

    func checkAndDownload() {
        guard let updater = controller?.updater else { return }
        updater.automaticallyDownloadsUpdates = true
        updater.checkForUpdatesInBackground()
    }

    func check(includingSkipped: Bool) {
        if includingSkipped {
            // Where Sparkle remembers "Skip This Version". It only forgets that by itself when it opens a window.
            for key in ["SUSkippedVersion", "SUSkippedMajorVersion", "SUSkippedMajorSubreleaseVersion"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        controller?.updater.automaticallyDownloadsUpdates = false
        controller?.updater.checkForUpdateInformation()
    }

    // MARK: - SPUUpdaterDelegate

    func allowedChannels(for updater: SPUUpdater) -> Set<String> { channels }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        onResult?(.available(item.displayVersionString))
    }

    func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        installNow = immediateInstallHandler
        onResult?(.downloaded(item.displayVersionString))
        // Sparkle shows nothing, and installs it when SpillQuill quits.
        return true
    }

    func updater(
        _ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate item: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        if choice == .skip { onResult?(.skipped) }
    }

    func updater(
        _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        gate.holdsBack(installHandler)
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor check: SPUUpdateCheck, error: (any Error)?) {
        gate.reset()
        if let error = error as NSError? {
            let foundNothing = error.domain == SUSparkleErrorDomain && error.code == Int(SUError.noUpdateError.rawValue)
            if foundNothing {
                onResult?(.upToDate)
            } else if check == .updateInformation {
                // Sparkle's window has already shown any problem with installing.
                onResult?(.failed)
            }
        }
        if check == .updates {
            // After Sparkle has closed its window.
            Task { Alerts.returnToPreviousApp() }
        }
    }
}
#endif
