import Foundation
import Synchronization
import Testing
import SpillQuillCore
@testable import SpillQuillMac

final class FakeModel: LocalModel {
    let folder = FileManager.default.temporaryDirectory.appending(path: "spillquill-no-such-folder")
    let isDownloaded = false
    let calls = Mutex<[String]>([])
    let result: @Sendable () async throws -> Void

    init(_ result: @escaping @Sendable () async throws -> Void = {}) { self.result = result }

    private func log(_ call: String) { calls.withLock { $0.append(call) } }
    func download() async throws { log("download"); try await result() }
    func prepare() async { log("prepare") }
    func unload() async { log("unload") }
    func delete() async throws { log("delete") }
}

@MainActor
struct ParakeetTests {
    private let storage = TemporaryDefaults()

    private func make(_ engine: FakeModel, ready: Set<Vendor> = [.openAI]) -> (ParakeetModel, VendorChoice) {
        let choice = VendorChoice(ready: ready, defaults: storage.defaults)
        return (ParakeetModel(engine: engine, choice: choice), choice)
    }

    @Test func isOffUntilTheUserTurnsItOn() async {
        let engine = FakeModel()
        let (model, choice) = make(engine)
        var readyCalls = 0
        model.onReady = { readyCalls += 1 }
        #expect(model.status == .off)
        #expect(engine.calls.withLock { $0 }.isEmpty)

        model.turnOn()
        #expect(await eventually { model.status == .ready })
        #expect(readyCalls == 1)
        #expect(choice.inOrder == [.openAI, .parakeet])
        // Turning it on does not switch to it.
        #expect(choice.current == .openAI)
    }

    @Test func isUsedAtOnceWhenThereIsNothingElse() async {
        let engine = FakeModel()
        let (model, choice) = make(engine, ready: [])
        model.turnOn()
        #expect(await eventually { choice.current == .parakeet })
        #expect(await eventually { engine.calls.withLock { $0.contains("prepare") } })
    }

    @Test func reportsAFailedDownload() async {
        let (model, choice) = make(FakeModel { throw FakeError() })
        model.turnOn()
        #expect(await eventually { model.status == .failed("The download did not finish. It went wrong.") })
        #expect(choice.ready == [.openAI])
        #expect(await eventually { !model.isBusy })
    }

    @Test func cancellingDeletesWhatWasDownloaded() async {
        let engine = FakeModel { try await Task.sleep(for: .seconds(60)) }
        let (model, choice) = make(engine)
        model.turnOn()
        #expect(await eventually { engine.calls.withLock { $0 } == ["download"] })
        model.cancel()
        #expect(await eventually { model.status == .off && !model.isBusy })
        #expect(engine.calls.withLock { $0 }.contains("delete"))
        #expect(choice.ready == [.openAI])
    }

    @Test func leavesMemoryWhenAnotherVendorIsChosen() async {
        let engine = FakeModel()
        let (model, choice) = make(engine, ready: [.openAI, .parakeet])
        #expect(model.status == .ready)
        choice.select(.parakeet)
        model.selectionChanged()
        #expect(await eventually { engine.calls.withLock { $0 } == ["prepare"] })
        choice.select(.openAI)
        model.selectionChanged()
        #expect(await eventually { engine.calls.withLock { $0 } == ["prepare", "unload"] })
        await model.remove()
        #expect(model.status == .off)
        #expect(choice.ready == [.openAI])
    }
}
