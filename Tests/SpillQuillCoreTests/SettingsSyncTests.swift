import Foundation
import Testing
@testable import SpillQuillCore

/// iCloud as seen by several devices. Nothing arrives until `deliver`, as in real life.
@MainActor
private final class FakeCloud {
    final class Device: CloudStoring {
        var onEvent: (@MainActor (CloudEvent) -> Void)?
        var data: Data?
        var isAvailable = true
        var hasNews = false
        func read() -> Data? { data }
        func write(_ data: Data) {
            self.data = data
            hasNews = true
        }
        var refreshes = 0
        func refresh() { refreshes += 1 }
    }

    private(set) var stored: Data?
    var devices: [Device] = []

    /// The last one to arrive replaces everything, as iCloud does. Returns how many rounds it took to settle.
    @discardableResult func deliver() -> Int {
        var rounds = 0
        while let sender = devices.first(where: \.hasNews), rounds < 20 {
            rounds += 1
            sender.hasNews = false
            stored = sender.data
            for device in devices where device !== sender && device.data != stored {
                device.data = stored
                // What it had not sent yet is gone.
                device.hasNews = false
                device.onEvent?(.changed)
            }
        }
        return rounds
    }
}

@MainActor
private final class FakeMac {
    let settings: AppSettings
    let sync: SettingsSync
    let device = FakeCloud.Device()
    private let storage: TemporaryDefaults

    init(_ cloud: FakeCloud, clock: Clock, isOn: Bool = true, isHeld: Bool = false) throws {
        storage = try TemporaryDefaults()
        settings = AppSettings(defaults: storage.defaults)
        sync = SettingsSync(settings: settings, cloud: device, defaults: storage.defaults, now: { clock.tick() })
        cloud.devices.append(device)
        device.data = cloud.stored
        if isHeld { sync.hold() } else if isOn { sync.start() } else { sync.turnOff() }
    }

    /// The same settings after a restart of the app.
    func restarted(_ clock: Clock) -> (AppSettings, SettingsSync) {
        let settings = AppSettings(defaults: storage.defaults)
        return (settings, SettingsSync(
            settings: settings, cloud: device, defaults: storage.defaults, now: { clock.tick() }
        ))
    }
}

@MainActor
private final class Clock {
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    func tick() -> Date {
        now += 1
        return now
    }
}

@MainActor
struct SettingsSyncTests {
    private let cloud = FakeCloud()
    private let clock = Clock()

    @Test func newDeviceTakesNothingUntilItStarts() throws {
        let a = try FakeMac(cloud, clock: clock)
        try a.settings.addTerm("SpillQuill")
        try a.settings.setLanguages(["en", "fr"])
        cloud.deliver()
        let b = try FakeMac(cloud, clock: clock, isHeld: true)
        #expect(b.sync.cloudSummary() == SettingsSync.Summary(words: 1, replacements: 0, languages: ["en", "fr"]))
        try b.settings.addTerm("typed during setup")
        try a.settings.addTerm("later")
        cloud.deliver()
        #expect(b.settings.vocabulary == ["typed during setup"])

        b.sync.start()
        cloud.deliver()
        #expect(Set(b.settings.vocabulary) == ["SpillQuill", "later", "typed during setup"])
    }

    @Test func summarySaysNothingWithoutSettings() throws {
        let a = try FakeMac(cloud, clock: clock, isHeld: true)
        #expect(a.sync.cloudSummary() == nil)
    }

    @Test func copiesEverythingToAnotherMac() throws {
        let a = try FakeMac(cloud, clock: clock)
        try a.settings.addTerm("SpillQuill")
        try a.settings.setLanguages(["en", "fr"])
        try a.settings.saveReplacement(Replacement(heard: "spill quill", wanted: "SpillQuill"))
        a.settings.setLeavesOutFillers(false)
        cloud.deliver()
        let b = try FakeMac(cloud, clock: clock)
        #expect(b.settings.transcriptionOptions == a.settings.transcriptionOptions)
        #expect(b.settings.replacements == a.settings.replacements)

        b.settings.removeTerm("SpillQuill")
        b.settings.setLeavesOutFillers(true)
        cloud.deliver()
        #expect(a.settings.vocabulary.isEmpty)
        #expect(a.settings.leavesOutFillers)
    }

    @Test func keepsChangesMadeAtTheSameTime() throws {
        let a = try FakeMac(cloud, clock: clock), b = try FakeMac(cloud, clock: clock)
        for term in ["one", "two", "three"] { try a.settings.addTerm(term) }
        cloud.deliver()
        #expect(b.settings.vocabulary == ["one", "two", "three"])

        // Neither has heard from the other yet, and iCloud keeps only one of the two versions.
        try a.settings.addTerm("from a")
        a.settings.removeTerm("one")
        try b.settings.addTerm("from b")
        b.settings.removeTerm("two")
        #expect(cloud.deliver() < 5)
        #expect(a.settings.vocabulary == ["three", "from a", "from b"])
        #expect(b.settings.vocabulary == a.settings.vocabulary)
    }

    /// Whatever happens in whatever order, all Macs end up the same.
    @Test(arguments: 1...20) func alwaysSettles(seed: UInt64) throws {
        var random = seed &* 0x9E37_79B9_7F4A_7C15
        func next(_ limit: Int) -> Int {
            random ^= random << 13
            random ^= random >> 7
            random ^= random << 17
            return Int(random % UInt64(limit))
        }
        let macs = try (0..<3).map { _ in try FakeMac(cloud, clock: clock) }
        for _ in 0..<80 {
            let mac = macs[next(3)], settings = mac.settings
            let word = "word \(next(8))"
            switch next(9) {
            case 0, 1: try settings.addTerm(word)
            case 2: settings.removeTerm(word)
            case 3: try settings.saveReplacement(Replacement(heard: word, wanted: ""))
            case 4: if let first = settings.replacements.first { settings.removeReplacement(id: first.id) }
            case 5:
                if var last = settings.replacements.last {
                    last.wanted = word
                    try settings.saveReplacement(last)
                }
            case 6: settings.setLeavesOutFillers(next(2) == 0)
            case 7: if mac.sync.isOn { mac.sync.turnOff() } else { mac.sync.turnOn() }
            default: #expect(cloud.deliver() < 20)
            }
        }
        for mac in macs { mac.sync.turnOn() }
        #expect(cloud.deliver() < 20)
        for mac in macs.dropFirst() {
            #expect(mac.settings.vocabulary == macs[0].settings.vocabulary)
            #expect(mac.settings.replacements == macs[0].settings.replacements)
            #expect(mac.settings.leavesOutFillers == macs[0].settings.leavesOutFillers)
        }
    }

    @Test func turningItOnLosesNothing() throws {
        let a = try FakeMac(cloud, clock: clock, isOn: false), b = try FakeMac(cloud, clock: clock, isOn: false)
        try a.settings.addTerm("a")
        try b.settings.addTerm("b")
        for mac in [a, b] {
            try mac.settings.addTerm("both")
            // Typed on each Mac, so with different ids.
            try mac.settings.saveReplacement(Replacement(heard: "um", wanted: ""))
        }
        b.settings.setLeavesOutFillers(false)
        // Both before the first download has finished.
        a.sync.turnOn()
        b.sync.turnOn()
        cloud.deliver()
        #expect(Set(a.settings.vocabulary) == ["a", "b", "both"])
        #expect(b.settings.vocabulary == a.settings.vocabulary)
        #expect(a.settings.replacements.count == 1)
        #expect(b.settings.replacements == a.settings.replacements)
        #expect(!a.settings.leavesOutFillers && !b.settings.leavesOutFillers)
    }

    /// Also when iCloud's news did not come with an event.
    @Test func syncsNowWhenAsked() throws {
        let a = try FakeMac(cloud, clock: clock), b = try FakeMac(cloud, clock: clock)
        try a.settings.addTerm("SpillQuill")
        let sent = try #require(a.device.data)
        b.device.data = sent
        let refreshes = b.device.refreshes
        b.sync.syncNow()
        #expect(b.device.refreshes == refreshes + 1)
        #expect(b.settings.vocabulary == ["SpillQuill"])

        b.sync.turnOff()
        b.sync.syncNow()
        #expect(b.device.refreshes == refreshes + 1)
    }

    @Test func remembersWhenItLastSynced() throws {
        let a = try FakeMac(cloud, clock: clock)
        let first = try #require(a.sync.lastSynced)
        a.sync.syncNow()
        let second = try #require(a.sync.lastSynced)
        #expect(second > first)
        #expect(a.restarted(clock).1.lastSynced == second)
    }

    @Test func doesNotSayItSyncedWhenItCouldNot() throws {
        let a = try FakeMac(cloud, clock: clock)
        let last = a.sync.lastSynced
        a.device.isAvailable = false
        a.sync.syncNow()
        #expect(!a.sync.isAvailable)
        #expect(a.sync.lastSynced == last)

        a.device.isAvailable = true
        a.device.data = Data(#"{"version":2}"#.utf8)
        a.device.onEvent?(.changed)
        #expect(a.sync.problem == .needsUpdate)
        #expect(a.sync.lastSynced == last)
    }

    @Test func showsForAMomentThatItSyncs() async throws {
        let storage = try TemporaryDefaults()
        let sync = SettingsSync(
            settings: AppSettings(defaults: storage.defaults), cloud: FakeCloud.Device(), defaults: storage.defaults,
            feedback: .milliseconds(20)
        )
        sync.start()
        #expect(!sync.isSyncing)
        sync.syncNow()
        #expect(sync.isSyncing)
        for _ in 0..<200 where sync.isSyncing { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!sync.isSyncing)
    }

    @Test func isOnUntilTurnedOff() throws {
        let storage = try TemporaryDefaults()
        let device = FakeCloud.Device()
        let make = { SettingsSync(settings: AppSettings(defaults: storage.defaults), cloud: device, defaults: storage.defaults) }
        #expect(make().isOn)
        make().turnOff()
        #expect(!make().isOn)
    }

    @Test func offMeansOff() throws {
        let a = try FakeMac(cloud, clock: clock), b = try FakeMac(cloud, clock: clock)
        try a.settings.addTerm("one")
        cloud.deliver()
        b.sync.turnOff()
        #expect(b.settings.vocabulary == ["one"])
        a.settings.removeTerm("one")
        try b.settings.addTerm("two")
        cloud.deliver()
        #expect(a.settings.vocabulary.isEmpty)
        #expect(b.settings.vocabulary == ["one", "two"])
        // What is on this Mac counts as wanted again.
        b.sync.turnOn()
        cloud.deliver()
        #expect(a.settings.vocabulary == ["one", "two"])
    }

    @Test func noticesWhatChangedWhileItWasNotRunning() throws {
        let a = try FakeMac(cloud, clock: clock), b = try FakeMac(cloud, clock: clock)
        try a.settings.addTerm("one")
        cloud.deliver()
        let (settings, sync) = a.restarted(clock)
        #expect(sync.isOn)
        b.settings.removeTerm("one")
        cloud.deliver()
        sync.start()
        #expect(settings.vocabulary.isEmpty)
    }

    @Test func keepsTheOrderOfReplacements() throws {
        let a = try FakeMac(cloud, clock: clock), b = try FakeMac(cloud, clock: clock)
        for heard in ["one", "two", "three"] {
            try a.settings.saveReplacement(Replacement(heard: heard, wanted: ""))
        }
        cloud.deliver()
        var second = b.settings.replacements[1]
        second.wanted = "2"
        try b.settings.saveReplacement(second)
        cloud.deliver()
        #expect(a.settings.replacements.map(\.heard) == ["one", "two", "three"])
        #expect(a.settings.replacements[1].wanted == "2")
    }

    @Test func putsAnItemBackWhereItWas() {
        var list = SyncedList<String>()
        func record(_ items: [String], at time: Double) {
            list.record(items.map { ($0, $0) }, now: Date(timeIntervalSinceReferenceDate: time)) { _ in true }
        }
        record(["a", "b", "c"], at: 1)
        record(["a", "c"], at: 2)
        record(["a", "b", "c"], at: 3)
        #expect(list.items == ["a", "b", "c"])
        record(["new", "a", "b", "c"], at: 4)
        #expect(list.items == ["new", "a", "b", "c"])
    }

    @Test func doesNotDeleteWhatItDoesNotKnow() throws {
        let a = try FakeMac(cloud, clock: clock)
        try a.settings.addTerm("one")
        var state = try JSONDecoder().decode(SyncState.self, from: #require(a.device.data))
        state.languages.record([("tlh", "tlh")], now: clock.tick()) { _ in true }
        a.device.data = try JSONEncoder().encode(state)
        a.device.onEvent?(.changed)
        #expect(a.settings.languages.isEmpty)
        try a.settings.addTerm("two")
        let after = try JSONDecoder().decode(SyncState.self, from: #require(a.device.data))
        #expect(after.languages.items == ["tlh"])
        #expect(after.vocabulary.items == ["one", "two"])
    }

    @Test func leavesNewerDataAlone() throws {
        let a = try FakeMac(cloud, clock: clock)
        let newer = Data(#"{"version":2,"somethingNew":[]}"#.utf8)
        a.device.data = newer
        a.device.onEvent?(.changed)
        try a.settings.addTerm("one")
        #expect(a.device.data == newer)
        #expect(a.sync.problem == .needsUpdate)
        #expect(a.settings.vocabulary == ["one"])
    }

    @Test func replacesDamagedDataAndSaysWhenItIsFull() throws {
        let a = try FakeMac(cloud, clock: clock)
        try a.settings.addTerm("one")
        a.device.data = Data("{".utf8)
        a.device.onEvent?(.changed)
        let state = try JSONDecoder().decode(SyncState.self, from: #require(a.device.data))
        #expect(state.vocabulary.items == ["one"])
        a.device.onEvent?(.full)
        #expect(a.sync.problem == .full)
    }

    @Test func forgetsRemovalsAfterAYear() throws {
        let a = try FakeMac(cloud, clock: clock)
        try a.settings.addTerm("one")
        a.settings.removeTerm("one")
        var state = try JSONDecoder().decode(SyncState.self, from: #require(a.device.data))
        #expect(state.vocabulary.entries["one"]?.value == .some(nil))
        clock.now += 366 * 24 * 60 * 60
        try a.settings.addTerm("two")
        state = try JSONDecoder().decode(SyncState.self, from: #require(a.device.data))
        #expect(Set(state.vocabulary.entries.keys) == ["two"])
    }
}
