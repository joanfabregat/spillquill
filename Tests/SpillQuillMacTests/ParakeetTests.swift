import Foundation
import ParakeetCore
import Synchronization
import Testing
import SpillQuillCore
@testable import SpillQuillMac

final class FakeModel: LocalModel {
    let isDownloaded: Bool
    let steps: [Double]
    let calls = Mutex<[String]>([])
    let result: @Sendable () async throws -> Void

    init(
        steps: [Double] = [], isDownloaded: Bool = false, _ result: @escaping @Sendable () async throws -> Void = {}
    ) {
        (self.steps, self.isDownloaded, self.result) = (steps, isDownloaded, result)
    }

    private func log(_ call: String) { calls.withLock { $0.append(call) } }
    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        log("download")
        steps.forEach(progress)
        try await result()
    }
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

    @Test func deletesTheModelOfEarlierVersions() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "models-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = directory.appending(path: "parakeet-ultra/Encoder.mlmodelc")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try await ParakeetEngine(directory: directory).delete()
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "parakeet-ultra").path))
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

    @Test func showsHowFarTheDownloadIs() async {
        let (half, _) = make(FakeModel(steps: [0.5]) { try await Task.sleep(for: .seconds(60)) })
        half.turnOn()
        #expect(await eventually { half.status == .downloading(0.5) })
        half.cancel()

        let (whole, _) = make(FakeModel(steps: [0.5, 1]) { try await Task.sleep(for: .seconds(60)) })
        whole.turnOn()
        #expect(await eventually { whole.status == .preparing })
        whole.cancel()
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

    /// Files of the right size, so that nothing is downloaded.
    private func fill(_ folder: URL, with source: ModelSource) throws {
        for file in source.files {
            let place = folder.appending(path: file.path)
            try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: place.path, contents: nil)
            let handle = try FileHandle(forWritingTo: place)
            try handle.truncate(atOffset: UInt64(file.size))
            try handle.close()
        }
    }

    @Test(arguments: [false, true]) func forgetsTheStyleWithTheModel(cancels: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "models-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let runner = ParakeetEngine(directory: directory).runner
        try fill(runner.folder, with: .ultra)
        try fill(runner.folder(of: .casual), with: WritingStyle.casual.source)
        let styles = StyleChoice(runner: runner, defaults: storage.defaults)
        #expect(styles.current == nil)
        styles.choose(.casual)
        #expect(styles.current == .casual)
        #expect(StyleChoice(runner: runner, defaults: storage.defaults).current == .casual)

        let engine = FakeModel { try await Task.sleep(for: .seconds(60)) }
        let choice = VendorChoice(ready: cancels ? [.openAI] : [.openAI, .parakeet], defaults: storage.defaults)
        let model = ParakeetModel(engine: engine, choice: choice, styles: styles)
        if cancels {
            model.turnOn()
            #expect(await eventually { engine.calls.withLock { $0 } == ["download"] })
            model.cancel()
        } else {
            await model.remove()
        }
        #expect(await eventually { model.status == .off })
        #expect(styles.current == nil)
        #expect(StyleChoice(runner: runner, defaults: storage.defaults).current == nil)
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
