import Foundation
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
        func note() -> String? { UpdateSettings.note(for: updates) }
        #expect(note() == nil)
        updates.checkNow()
        #expect(note() == "Checking…")
        installer.finish(.upToDate)
        #expect(note() == "SpillQuill is up to date.")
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
        #expect(SparkleUpdater.makeUpdates(gate: RelaunchGate(isDictating: { false })) == nil)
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
