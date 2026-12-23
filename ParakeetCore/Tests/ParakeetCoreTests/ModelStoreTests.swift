import Foundation
import Synchronization
import Testing
@testable import ParakeetCore

final class ModelStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "parakeet-test-\(UUID().uuidString)")
    private let contents = ["a.bin": Data("one".utf8), "Encoder.mlmodelc/weights/b.bin": Data("three".utf8)]

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func make(_ asked: Fetched, broken: String? = nil) throws -> ModelStore {
        let files = try contents.sorted { $0.key < $1.key }.map { path, data in
            let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try data.write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            return ModelSource.File(path: path, size: Int64(data.count), sha256: try ModelStore.checksum(of: file))
        }
        var store = ModelStore(folder: folder, source: ModelSource(folder: URL(string: "https://example.com/model")!, files: files))
        store.fetch = { [contents] url, progress in
            asked.paths.withLock { $0.append(url.path) }
            let path = String(url.path.dropFirst("/model/".count))
            let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try (path == broken ? Data("xxxxx".utf8) : contents[path]!).write(to: file)
            progress(1)
            return file
        }
        return store
    }

    final class Fetched: Sendable {
        let paths = Mutex<[String]>([])
        let progress = Mutex<[Double]>([])
    }

    @Test func downloadsEverything() async throws {
        let asked = Fetched(), store = try make(asked)
        #expect(!store.isComplete)
        try await store.download { value in asked.progress.withLock { $0.append(value) } }
        #expect(store.isComplete)
        #expect(try Data(contentsOf: folder.appending(path: "Encoder.mlmodelc/weights/b.bin")) == Data("three".utf8))
        let progress = asked.progress.withLock { $0 }
        #expect(progress == progress.sorted())
        #expect(progress.last == 1)
    }

    @Test func goesOnWhereItStopped() async throws {
        let asked = Fetched(), store = try make(asked)
        try await store.download { _ in }
        try FileManager.default.removeItem(at: folder.appending(path: "a.bin"))
        asked.paths.withLock { $0 = [] }
        try await store.download { _ in }
        #expect(asked.paths.withLock { $0 } == ["/model/a.bin"])
    }

    @Test func refusesADamagedFile() async throws {
        let store = try make(Fetched(), broken: "Encoder.mlmodelc/weights/b.bin")
        await #expect(throws: (any Error).self) { try await store.download { _ in } }
        #expect(!store.isComplete)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "Encoder.mlmodelc/weights/b.bin").path))
    }

    @Test func deletesEverything() async throws {
        let store = try make(Fetched())
        try await store.download { _ in }
        try store.delete()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try store.delete()
    }
}
