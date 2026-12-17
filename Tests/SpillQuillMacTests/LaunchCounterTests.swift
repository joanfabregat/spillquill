import Foundation
import Synchronization
import Testing
@testable import SpillQuillMac

@MainActor
struct LaunchCounterTests {
    private final class Outbox: Sendable {
        let requests = Mutex<[URLRequest]>([])
    }

    private let storage = TemporaryDefaults()
    private let outbox = Outbox()

    private func makeCounter(version: String?) -> LaunchCounter {
        LaunchCounter(defaults: storage.defaults, version: version) { [outbox] request in
            outbox.requests.withLock { $0.append(request) }
        }
    }

    @Test func sendsOnlyTheVersion() async throws {
        let counter = makeCounter(version: "1.2.3")
        #expect(counter.isOn == Edition.countsLaunchesByDefault)
        counter.set(true)
        await counter.count()?.value
        let request = try #require(outbox.requests.withLock { $0 }.first)
        #expect(request.url == LaunchCounter.address)
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasSuffix("SpillQuill/1.2.3") == true)
    }

    @Test(arguments: ["0.0.0-dev", nil]) func ignoresCopiesBuiltFromTheSource(version: String?) {
        #expect(makeCounter(version: version).count() == nil)
    }

    @Test func staysOff() {
        makeCounter(version: "1.2.3").set(false)
        let counter = makeCounter(version: "1.2.3")
        #expect(!counter.isOn)
        #expect(counter.count() == nil)
        counter.set(true)
        #expect(makeCounter(version: "1.2.3").isOn)
    }
}
