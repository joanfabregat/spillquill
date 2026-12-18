import AppKit
import Testing
@testable import SpillQuillMac

@MainActor
struct UpdateTests {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 0)
    }

    private let storage = TemporaryDefaults()
    private let installer = FakeUpdateInstaller()
    private let clock = Clock()
    private let updates: Updates

    init() {
        updates = Updates(
            version: "0.1.0", installer: installer, defaults: storage.defaults, now: { [clock] in clock.now }
        )
    }

    @Test func looksOnceADay() {
        updates.checkIfDue()
        installer.finish(.upToDate)
        clock.now += Updates.interval - 1
        updates.checkIfDue()
        #expect(installer.checks == [false])
        clock.now += 1
        updates.checkIfDue()
        #expect(installer.checks == [false, false])
    }

    @Test func looksAgainSoonAfterAFailure() {
        updates.checkIfDue()
        installer.finish(.failed)
        updates.checkIfDue()
        #expect(installer.checks.count == 2)
    }

    @Test func canBeTurnedOff() {
        #expect(updates.checksDaily)
        updates.setChecksDaily(false)
        updates.checkIfDue()
        #expect(installer.checks.isEmpty)
        #expect(!Updates(version: "0.1.0", installer: installer, defaults: storage.defaults).checksDaily)
    }

    @Test func looksWhenAskedEvenIfTurnedOff() {
        updates.setChecksDaily(false)
        updates.checkNow()
        #expect(installer.checks == [true])
    }

    @Test func doesNotLookWhileInstalling() {
        installer.isBusy = true
        updates.checkNow()
        #expect(installer.checks.isEmpty)
        #expect(updates.status == .idle)
    }

    @Test func settingsShowTheResult() {
        func note() -> String? { UpdateSettings.note(for: updates, now: clock.now) }
        #expect(note() == nil)
        updates.checkNow()
        #expect(note() == "Checking…")
        installer.finish(.upToDate)
        #expect(note() == "SpillQuill is up to date. Checked today at \(clock.now.formatted(date: .omitted, time: .shortened)).")
        updates.checkNow()
        installer.finish(.failed)
        #expect(note()?.hasPrefix("Could not check") == true)
        updates.checkNow()
        installer.finish(.available("0.2.0"))
        #expect(note() == "Version 0.2.0 is available.")
    }

    @Test func remembersAnUpdateWhenTheNextCheckFails() {
        updates.checkNow()
        installer.finish(.available("0.2.0"))
        updates.checkNow()
        installer.finish(.failed)
        #expect(updates.available == "0.2.0")
    }

    @Test func forgetsASkippedUpdate() {
        updates.checkNow()
        installer.finish(.available("0.2.0"))
        installer.finish(.skipped)
        #expect(updates.available == nil)
        #expect(updates.status == .idle)
    }

    @Test func onlyBetasFollowTheBetas() {
        #expect(Updates.channels(for: "0.2.0-beta.1") == ["beta"])
        #expect(Updates.channels(for: "0.2.0").isEmpty)
    }

    @Test func localBuildsHaveNoUpdater() {
        #expect(Edition.makeUpdates(gate: RelaunchGate(isDictating: { false })) == nil)
    }

    // MARK: - Installing automatically

    @Test func installsAutomaticallyOnlyWhenAsked() {
        #expect(!updates.installsAutomatically)
        updates.setInstallsAutomatically(true)
        #expect(installer.downloads == 1)
        #expect(installer.checks.isEmpty)
        #expect(Updates(version: "0.1.0", installer: installer, defaults: storage.defaults).installsAutomatically)
    }

    @Test func downloadsWithTheDailyCheck() {
        updates.setInstallsAutomatically(true)
        installer.finish(.upToDate)
        clock.now += Updates.interval
        updates.checkIfDue()
        #expect(installer.downloads == 2)
        #expect(installer.checks.isEmpty)
    }

    @Test func doesNotDownloadWhenTheDailyCheckIsOff() {
        updates.setChecksDaily(false)
        updates.setInstallsAutomatically(true)
        #expect(installer.downloads == 0)
    }

    @Test func turningItOnLooksAgainAtOnce() {
        updates.checkIfDue()
        installer.finish(.available("0.2.0"))
        updates.setInstallsAutomatically(true)
        #expect(installer.downloads == 1)
    }

    @Test func aDownloadedUpdateWaitsForTheRestart() {
        updates.setInstallsAutomatically(true)
        installer.finish(.available("0.2.0"))
        #expect(!updates.isDownloaded)
        installer.finish(.downloaded("0.2.0"))
        #expect(updates.isDownloaded)
        #expect(UpdateSettings.note(for: updates) == "Version 0.2.0 is ready. It installs when SpillQuill quits.")
        #expect(UpdateSettings.installTitle(for: updates, version: "0.2.0") == "Restart to Update")
        #expect(StatusMenu.updateTitle(updates) == "Restart to Update to 0.2.0")
        updates.install()
        #expect(installer.installs == 1)
    }

    // MARK: - What shows it

    @Test func theMenuOffersAnUpdateOnceFound() {
        #expect(StatusMenu.updateTitle(nil) == nil)
        #expect(StatusMenu.updateTitle(updates) == nil)
        updates.checkNow()
        installer.finish(.available("0.2.0"))
        #expect(StatusMenu.updateTitle(updates) == "Update to 0.2.0…")
    }

    @Test func theMenuBarIconSaysWhenAnUpdateWaits() {
        #expect(StatusItemController.label(.idle, updateWaiting: true) == "SpillQuill, update available")
        #expect(StatusItemController.label(.idle, updateWaiting: false) == "SpillQuill")
        // While recording, the icon says that instead.
        #expect(
            StatusItemController.label(.recording, updateWaiting: true)
                == StatusItemController.label(.recording, updateWaiting: false)
        )
        let dot = UpdateDot.image(NSImage(size: NSSize(width: 18, height: 18)), accessibilityDescription: "SpillQuill")
        #expect(!dot.isTemplate)
    }

    @Test func theAboutButtonChecksOrInstalls() {
        #expect(UpdateButton.title(for: updates) == "Check for Updates…")
        updates.checkNow()
        installer.finish(.available("0.2.0"))
        #expect(UpdateButton.title(for: updates) == "Update to 0.2.0…")
    }

    /// Only the edition from GitHub updates itself: the App Store updates the other one.
    @Test func onlyTheGitHubEditionShowsUpdates() {
        let gate = RelaunchGate(isDictating: { false })
        #if FullEdition
        // Test builds have no public key, so they cannot check either. The code that would is built in.
        #expect(Edition.makeUpdates(gate: gate) == nil)
        #expect(Edition.usesAccessibility)
        #else
        #expect(Edition.makeUpdates(gate: gate) == nil)
        #expect(!Edition.usesAccessibility)
        #endif
    }
}

@MainActor
struct RelaunchGateTests {
    private final class Dictation {
        var isRunning = false
        var restarts = 0
        var quits = 0
    }

    private let dictation = Dictation()
    private let gate: RelaunchGate

    init() {
        gate = RelaunchGate(isDictating: { [dictation] in dictation.isRunning })
    }

    private func restart() { dictation.restarts += 1 }
    private func quit() { dictation.quits += 1 }

    @Test func restartsRightAwayWhenIdle() {
        #expect(!gate.holdsBack(restart))
    }

    @Test func waitsForTheDictationToEnd() async {
        dictation.isRunning = true
        #expect(gate.holdsBack(restart))
        // From recording to transcribing.
        gate.dictationChanged()
        await Task.yield()
        #expect(dictation.restarts == 0)

        dictation.isRunning = false
        gate.dictationChanged()
        #expect(dictation.restarts == 0)
        #expect(await eventually { dictation.restarts == 1 })
        gate.dictationChanged()
        await Task.yield()
        #expect(dictation.restarts == 1)
    }

    @Test func keepsWaitingWhenANewDictationFollows() async {
        dictation.isRunning = true
        #expect(gate.holdsBack(restart))
        dictation.isRunning = false
        gate.dictationChanged()
        dictation.isRunning = true
        await Task.yield()
        #expect(dictation.restarts == 0)
        dictation.isRunning = false
        gate.dictationChanged()
        #expect(await eventually { dictation.restarts == 1 })
    }

    @Test func aDictationThatStartsLastMinuteDelaysTheQuit() async {
        #expect(!gate.holdsBack(restart))
        dictation.isRunning = true
        #expect(!gate.allowsQuitting(otherwise: quit))
        dictation.isRunning = false
        gate.dictationChanged()
        #expect(await eventually { dictation.quits == 1 })
        #expect(gate.allowsQuitting(otherwise: quit))
    }

    @Test func theUserCanAlwaysQuit() {
        dictation.isRunning = true
        #expect(gate.allowsQuitting(otherwise: quit))
        #expect(gate.holdsBack(restart))
        #expect(gate.allowsQuitting(otherwise: quit))
    }

    @Test func forgetsAnUpdateThatFailed() {
        #expect(!gate.holdsBack(restart))
        gate.reset()
        dictation.isRunning = true
        #expect(gate.allowsQuitting(otherwise: quit))
    }
}

@MainActor
struct UpdateNoteTests {
    @Test func saysWhenItLastChecked() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let checked = Date(timeIntervalSince1970: 10 * 60 * 60)
        let sameDay = checked.addingTimeInterval(60 * 60)
        #expect(UpdateSettings.checked(checked, now: sameDay, calendar: calendar).hasPrefix("Checked today at "))
        let nextWeek = checked.addingTimeInterval(7 * 24 * 60 * 60)
        #expect(UpdateSettings.checked(checked, now: nextWeek, calendar: calendar).hasPrefix("Checked on "))
    }
}
