import Foundation
import Testing
@testable import ParakeetCore

/// A model that is there once the test says so.
private actor Slow {
    private(set) var loads = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func load() async -> String {
        loads += 1
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
        return "best"
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private actor Order {
    private(set) var names: [String] = []
    func add(_ name: String) -> String {
        names.append(name)
        return name
    }
}

struct LoaderTests {
    private struct Broken: Error {}

    @Test func usesTheStandInWhileTheModelLoads() async throws {
        let slow = Slow()
        let loader = Loader(patience: .milliseconds(20)) { await slow.load() } standIn: { "stand-in" }
        #expect(try await loader.soonest() == "stand-in")
        #expect(try await loader.soonest() == "stand-in")
        await slow.open()
        #expect(try await loader.best() == "best")
        #expect(try await loader.soonest() == "best")
        #expect(await slow.loads == 1)
    }

    @Test func needsNoStandInWhenTheModelIsQuick() async throws {
        let loader = Loader(patience: .seconds(30)) { "best" } standIn: { throw Broken() }
        #expect(try await loader.soonest() == "best")
    }

    @Test func usesTheStandInWhenTheModelFails() async throws {
        let loader = Loader<String>(patience: .seconds(30)) { throw Broken() } standIn: { "stand-in" }
        #expect(try await loader.soonest() == "stand-in")
        await #expect(throws: Broken.self) { try await loader.best() }
    }

    @Test func failsWhenBothFail() async {
        let loader = Loader<String>(patience: .seconds(30)) { throw Broken() } standIn: { throw Broken() }
        await #expect(throws: Broken.self) { try await loader.soonest() }
    }

    @Test func waitsOnlyOnceForTheModel() async throws {
        let slow = Slow()
        let loader = Loader(patience: .milliseconds(200)) { await slow.load() } standIn: { "stand-in" }
        _ = try await loader.soonest()
        let time = try await ContinuousClock().measure { for _ in 1...20 { _ = try await loader.soonest() } }
        #expect(time < .seconds(2))
        await slow.open()
    }

    /// Core ML would load it after the model, minutes later.
    @Test func loadsTheStandInFirst() async throws {
        let order = Order()
        let loader = Loader(patience: .seconds(30)) { await order.add("best") } standIn: { await order.add("stand-in") }
        #expect(try await loader.soonest() == "best")
        #expect(await order.names == ["stand-in", "best"])
    }

    /// Starting over would make the user wait minutes again.
    @Test func unloadingDoesNotStartOver() async throws {
        let order = Order()
        let slow = Slow()
        let loader = Loader(patience: .milliseconds(20)) { await slow.load() } standIn: { await order.add("stand-in") }
        _ = try await loader.soonest()
        await loader.unload()
        #expect(try await loader.soonest() == "stand-in")
        #expect(await order.names == ["stand-in"])
        await slow.open()
        #expect(try await loader.best() == "best")
        #expect(await slow.loads == 1)
    }

    @Test func loadsAgainAfterUnloading() async throws {
        let slow = Slow()
        await slow.open()
        let loader = Loader(patience: .seconds(30)) { await slow.load() } standIn: { "stand-in" }
        _ = try await loader.best()
        await loader.unload()
        #expect(try await loader.soonest() == "best")
        #expect(await slow.loads == 2)
    }
}
