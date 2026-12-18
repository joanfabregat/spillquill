import Foundation
import Observation

/// What the updater reports after it looked for a new version.
enum UpdateResult: Equatable {
    case available(String)
    /// Downloaded by itself, and installed when SpillQuill quits, or sooner when the user asks.
    case downloaded(String)
    case upToDate
    /// The user chose to pass over the version that was found.
    case skipped
    case failed
}

/// Finds and installs new versions. `SparkleUpdater` is the real one.
@MainActor
protocol UpdateInstalling: AnyObject {
    var onResult: (@MainActor (UpdateResult) -> Void)? { get set }
    /// Looking and installing cannot happen at the same time.
    var isBusy: Bool { get }
    /// Looks for a new version without showing anything.
    func check(includingSkipped: Bool)
    /// Looks for a new version and downloads it without showing anything, to install when SpillQuill quits.
    func checkAndDownload()
    /// Installs a downloaded version now, or else opens the window that installs it.
    func install()
}

/// When to look for updates, and what the menu and the settings show about them. Builds that cannot update
/// themselves do not have one.
@MainActor
@Observable
final class Updates {
    enum Status {
        case idle, checking, upToDate, failed
    }

    static let interval: TimeInterval = 24 * 60 * 60
    private static let dailyKey = "checksForUpdates"
    private static let automaticKey = "installsUpdates"

    let version: String
    private(set) var status = Status.idle
    private(set) var available: String?
    private(set) var checksDaily: Bool
    /// Whether new versions are downloaded and installed without asking. Only while the daily check is on.
    private(set) var installsAutomatically: Bool
    /// The version that was found has been downloaded, and installs when SpillQuill quits.
    private(set) var isDownloaded = false
    /// When GitHub last answered, for the settings.
    private(set) var lastChecked: Date?
    /// For the menu bar, which is not SwiftUI and so does not follow the changes by itself.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    private let installer: any UpdateInstalling
    private let defaults: UserDefaults
    private let now: () -> Date
    private var lastAnswer: Date?

    init(
        version: String, installer: any UpdateInstalling, defaults: UserDefaults, now: @escaping () -> Date = Date.init
    ) {
        self.version = version
        self.installer = installer
        self.defaults = defaults
        self.now = now
        checksDaily = defaults.object(forKey: Self.dailyKey) as? Bool ?? true
        installsAutomatically = defaults.bool(forKey: Self.automaticKey)
        installer.onResult = { [weak self] in self?.received($0) }
    }

    /// Betas are offered only to people who already use one.
    static func channels(for version: String) -> Set<String> {
        version.contains("-beta.") ? ["beta"] : []
    }

    /// Looks once soon after the app opens, because it does not remember what it found before, and then daily.
    func start() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            while let self {
                self.checkIfDue()
                // Often enough to try again soon when the Mac was offline.
                try? await Task.sleep(for: .seconds(60 * 60))
            }
        }
    }

    func setChecksDaily(_ value: Bool) {
        checksDaily = value
        defaults.set(value, forKey: Self.dailyKey)
        checkIfDue()
    }

    func setInstallsAutomatically(_ value: Bool) {
        installsAutomatically = value
        defaults.set(value, forKey: Self.automaticKey)
        // Looks again, so that a version found earlier is downloaded now.
        if value { lastAnswer = nil }
        checkIfDue()
    }

    func checkIfDue() {
        guard checksDaily else { return }
        if let lastAnswer, now().timeIntervalSince(lastAnswer) < Self.interval { return }
        guard installsAutomatically else { return check(includingSkipped: false) }
        guard status != .checking, !installer.isBusy else { return }
        status = .checking
        installer.checkAndDownload()
    }

    /// The button in the settings.
    func checkNow() { check(includingSkipped: true) }

    func install() { installer.install() }

    private func check(includingSkipped: Bool) {
        guard status != .checking, !installer.isBusy else { return }
        status = .checking
        installer.check(includingSkipped: includingSkipped)
    }

    private func received(_ result: UpdateResult) {
        defer { onChange?() }
        switch result {
        case .available(let version):
            available = version
            isDownloaded = false
            status = .idle
        case .downloaded(let version):
            available = version
            isDownloaded = true
            status = .idle
        case .upToDate:
            available = nil
            isDownloaded = false
            status = .upToDate
        case .skipped:
            available = nil
            isDownloaded = false
            status = .idle
        case .failed:
            // A version that was found earlier is still there.
            status = .failed
            return
        }
        lastAnswer = now()
        lastChecked = lastAnswer
    }
}
