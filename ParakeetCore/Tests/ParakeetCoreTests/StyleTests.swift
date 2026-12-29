import Foundation
import Synchronization
import Testing
@testable import ParakeetCore

final class StyleTests: Sendable {
    private struct Broken: Error {}

    private let directory = FileManager.default.temporaryDirectory.appending(path: "parakeet-test-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: directory) }

    // MARK: - Writing in a style

    private static let folder = URL(filePath: "/styles/casual")

    /// Says which style wrote.
    private static func write(_ parts: String?) async throws -> String { parts ?? "standard" }

    @Test func writesInTheChosenStyle() async throws {
        let loads = Mutex(0)
        let style = ChosenStyle { folder in
            loads.withLock { $0 += 1 }
            return folder.lastPathComponent
        }
        #expect(try await style.text(Self.write) == "standard")
        await style.use(Self.folder)
        #expect(try await style.text(Self.write) == "casual")
        #expect(try await style.text(Self.write) == "casual")
        #expect(loads.withLock { $0 } == 1)
        await style.use(nil)
        #expect(try await style.text(Self.write) == "standard")
        #expect(await !style.failed)
    }

    /// With Core ML itself, which needs no model to find out that there is none.
    @Test(arguments: [false, true]) func writesWithoutAMissingOrBrokenStyle(isThere: Bool) async throws {
        if isThere {
            for part in ["Decoder.mlmodelc", "JointDecisionv3.mlmodelc"] {
                let folder = directory.appending(path: part)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data("broken".utf8).write(to: folder.appending(path: "coremldata.bin"))
            }
        }
        let style = ChosenStyle { try await WritingParts(folder: $0) }
        await style.use(directory)
        #expect(try await style.text { $0 == nil ? "standard" : "styled" } == "standard")
        #expect(await style.failed)
        await style.use(nil)
        #expect(await !style.failed)
    }

    @Test func writesAgainWhenAStyleFailsDuringADictation() async throws {
        let isBroken = Mutex(true)
        let style = ChosenStyle { $0.lastPathComponent }
        await style.use(Self.folder)
        let write: @Sendable (String?) async throws -> String = { parts in
            if parts != nil, isBroken.withLock({ $0 }) { throw Broken() }
            return parts ?? "standard"
        }
        #expect(try await style.text(write) == "standard")
        #expect(await style.failed)
        // Each recording tries again.
        isBroken.withLock { $0 = false }
        #expect(try await style.text(write) == "casual")
        #expect(await !style.failed)
    }

    @Test func doesNotBlameTheStyleForTheRecording() async throws {
        let style = ChosenStyle { $0.lastPathComponent }
        await style.use(Self.folder)
        await #expect(throws: Broken.self) { try await style.text { _ in throw Broken() } }
        #expect(await !style.failed)
    }

    @Test func stopsWhenCancelled() async throws {
        let style = ChosenStyle { $0.lastPathComponent }
        await style.use(Self.folder)
        let written = Mutex(0)
        let task = Task {
            try await style.text { _ in
                written.withLock { $0 += 1 }
                try await Task.sleep(for: .seconds(60))
                return ""
            }
        }
        while written.withLock({ $0 }) == 0 { await Task.yield() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(written.withLock { $0 } == 1)
        #expect(await !style.failed)
    }

    // MARK: - Files

    private let asked = Mutex<[String]>([])

    /// A runner whose model and style are one small file each.
    private func make(duringDownload: @escaping @Sendable () -> Void = {}) throws -> (ParakeetRunner, WritingStyle) {
        func source(_ name: String) throws -> ModelSource {
            let file = directory.appending(path: "sample")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(name.utf8).write(to: file)
            return ModelSource(folder: URL(string: "https://example.com/\(name)")!, files: [
                .init(path: "a.bin", size: Int64(name.utf8.count), sha256: try ModelStore.checksum(of: file)),
            ])
        }
        let runner = ParakeetRunner(directory: directory, source: try source("model")) { [weak self] url, _ in
            self?.asked.withLock { $0.append(url.path) }
            duringDownload()
            let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try Data(url.pathComponents[1].utf8).write(to: file)
            return file
        }
        return (runner, WritingStyle(name: "test", source: try source("style")))
    }

    private func addModel(to runner: ParakeetRunner) throws {
        try FileManager.default.createDirectory(at: runner.folder, withIntermediateDirectories: true)
        try Data("model".utf8).write(to: runner.folder.appending(path: "a.bin"))
    }

    @Test func downloadsAStyleOnItsOwn() async throws {
        let (runner, style) = try make()
        try addModel(to: runner)
        // The model is complete without any style.
        #expect(runner.isDownloaded)
        #expect(!runner.isDownloaded(style))
        try await runner.download(style)
        #expect(runner.isDownloaded(style))
        #expect(asked.withLock { $0 } == ["/style/a.bin"])
        await runner.use(style: runner.folder(of: style))
        try await runner.delete(style)
        #expect(!runner.isDownloaded(style))
        #expect(runner.isDownloaded)
    }

    @Test func deletesTheStylesWithTheModel() async throws {
        let (runner, style) = try make()
        try addModel(to: runner)
        try await runner.download(style)
        try await runner.delete()
        #expect(!runner.isDownloaded(style))
        #expect(!FileManager.default.fileExists(atPath: runner.folder.path))
    }

    @Test func downloadsNoStyleWithoutTheModel() async throws {
        let (runner, style) = try make()
        await #expect(throws: ParakeetRunner.Failure.self) { try await runner.download(style) }
        #expect(asked.withLock { $0 }.isEmpty)
    }

    @Test func keepsNoStyleOfAModelDeletedMeanwhile() async throws {
        let model = directory.appending(path: "parakeet-ultra-long")
        let (runner, style) = try make { try? FileManager.default.removeItem(at: model) }
        try addModel(to: runner)
        await #expect(throws: ParakeetRunner.Failure.self) { try await runner.download(style) }
        #expect(!runner.isDownloaded(style))
    }

    @Test func stylesReplaceOnlyTheWritingParts() {
        let ultra = Dictionary(uniqueKeysWithValues: ModelSource.ultra.files.map { ($0.path, $0.size) })
        for files in [WritingStyle.casual, .formal].map(\.source.files) {
            #expect(Set(files.map(\.path)) == Set(ultra.keys.filter { $0.hasPrefix("Decoder") || $0.hasPrefix("Joint") }))
            #expect(files.allSatisfy { $0.size == ultra[$0.path] })
        }
    }
}
