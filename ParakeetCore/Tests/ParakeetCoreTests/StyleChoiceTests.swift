import Foundation
import Synchronization
import Testing
@testable import ParakeetCore

/// With a runner whose model and style are one small file each. The style does not load, which some tests need.
@MainActor
final class StyleChoiceTests {
    private final class Server: Sendable {
        let asked = Mutex(0)
        /// What happens before a download ends.
        let wait = Mutex<@Sendable () async throws -> Void>({})
    }

    private struct Offline: LocalizedError { var errorDescription: String? { "No connection." } }

    private let directory = FileManager.default.temporaryDirectory.appending(path: "parakeet-test-\(UUID().uuidString)")
    private let server = Server()
    private let runner: ParakeetRunner
    private let style: WritingStyle
    /// Preferences in a temporary folder. A named suite would leave an empty file in ~/Library/Preferences.
    private let defaults: UserDefaults

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: directory.appending(path: "settings").path)!
        let sample = directory.appending(path: "sample")
        try Data("style".utf8).write(to: sample)
        let checksum = try ModelStore.checksum(of: sample)
        let address = URL(string: "https://example.com")!
        style = WritingStyle(name: "test", source: ModelSource(folder: address, files: [
            .init(path: "a.bin", size: 5, sha256: checksum),
        ]))
        let model = ModelSource(folder: address, files: [.init(path: "model.bin", size: 5, sha256: "")])
        runner = ParakeetRunner(directory: directory, source: model) { [server] _, progress in
            server.asked.withLock { $0 += 1 }
            progress(2)
            try await server.wait.withLock { $0 }()
            let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try Data("style".utf8).write(to: file)
            return file
        }
        try FileManager.default.createDirectory(at: runner.folder, withIntermediateDirectories: true)
        try Data("model".utf8).write(to: runner.folder.appending(path: "model.bin"))
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func make() -> StyleChoice { StyleChoice(runner: runner, styles: [style], defaults: defaults) }
    private func downloads(_ result: @escaping @Sendable () async throws -> Void) { server.wait.withLock { $0 = result } }
    private var askedCount: Int { server.asked.withLock { $0 } }

    private func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<1000 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    /// Chosen, downloaded and in use.
    private func makeChosen() async -> StyleChoice {
        let choice = make()
        choice.choose(style)
        #expect(await eventually { choice.current == style })
        return choice
    }

    @Test func startsInTheStandardStyleAndDownloadsNothing() async throws {
        let choice = make()
        #expect(choice.current == nil)
        #expect(choice.status(of: style) == .missing)
        try await Task.sleep(for: .milliseconds(50))
        #expect(askedCount == 0)
    }

    @Test func downloadsAStyleThatIsChosenAndThenUsesIt() async {
        let (gate, open) = AsyncStream<Void>.makeStream()
        downloads { for await _ in gate {} }
        let choice = make()
        choice.choose(style)
        #expect(await eventually { choice.status(of: style) == .downloading(0.4) })
        // Goes on as before meanwhile.
        #expect(choice.current == nil)
        #expect(choice.next == style)
        open.finish()
        #expect(await eventually { choice.current == style })
        #expect(choice.next == nil)
        #expect(choice.status(of: style) == .ready)

        // No second download to go back and forth.
        choice.choose(nil)
        #expect(choice.current == nil)
        choice.choose(style)
        #expect(choice.current == style)
        #expect(askedCount == 1)
    }

    @Test func staysInTheStandardStyleWhenThatIsChosenMeanwhile() async {
        let (gate, open) = AsyncStream<Void>.makeStream()
        downloads { for await _ in gate {} }
        let choice = make()
        choice.choose(style)
        #expect(await eventually { askedCount == 1 })
        choice.choose(nil)
        open.finish()
        #expect(await eventually { choice.status(of: style) == .ready })
        #expect(choice.current == nil)
    }

    @Test func cancelsADownload() async {
        downloads { try await Task.sleep(for: .seconds(60)) }
        let choice = make()
        choice.choose(style)
        #expect(await eventually { askedCount == 1 })
        choice.cancel(style)
        #expect(await eventually { choice.status(of: style) == .missing })
        #expect(choice.current == nil && choice.next == nil)
        #expect(!runner.isDownloaded(style))
    }

    @Test func triesAFailedDownloadAgain() async {
        downloads { throw Offline() }
        let choice = make()
        choice.choose(style)
        #expect(await eventually { choice.status(of: style) == .failed("The download did not finish. No connection.") })
        #expect(choice.current == nil && choice.next == nil)
        downloads {}
        #expect(await eventually {
            choice.download(style)
            return choice.current == style
        })
    }

    @Test func remembersTheChoice() async {
        _ = await makeChosen()
        let next = make()
        #expect(next.current == style)
        #expect(next.status(of: style) == .ready)
        next.choose(nil)
        #expect(make().current == nil)
        #expect(askedCount == 1)
    }

    @Test func removesAStyle() async {
        let choice = await makeChosen()
        await choice.remove(style)
        #expect(choice.current == nil)
        #expect(choice.status(of: style) == .missing)
        #expect(!runner.isDownloaded(style))
        #expect(make().current == nil)
    }

    @Test func startsAgainInTheStandardStyleAfterTheModelWasRemoved() async throws {
        let choice = await makeChosen()
        try await runner.delete()
        choice.reset()
        #expect(choice.current == nil)
        #expect(choice.status(of: style) == .missing)
        #expect(defaults.string(forKey: StyleChoice.key) == nil)
    }

    @Test func forgetsTheChoiceWhenTheModelIsGone() async throws {
        _ = await makeChosen()
        try FileManager.default.removeItem(at: runner.folder)
        #expect(make().current == nil)
        #expect(defaults.string(forKey: StyleChoice.key) == nil)
    }

    @Test func saysThatTheFilesOfTheStyleAreGoneAndDownloadsNothingByItself() async throws {
        _ = await makeChosen()
        try FileManager.default.removeItem(at: runner.folder(of: style))
        let choice = make()
        #expect(choice.status(of: style) == .unusable)
        choice.choose(style)
        try await Task.sleep(for: .milliseconds(50))
        #expect(askedCount == 1)
        choice.download(style)
        #expect(await eventually { choice.current == style && choice.status(of: style) == .ready })
        #expect(askedCount == 2)
    }

    @Test func saysThatAStyleDoesNotWorkAndDownloadsItAgain() async {
        let choice = await makeChosen()
        // Loads the style, which fails: its file is not a model.
        #expect(await eventually {
            await runner.prepare()
            return choice.status(of: style) == .unusable
        })
        choice.download(style)
        #expect(await eventually { choice.status(of: style) == .ready && choice.current == style })
        #expect(askedCount == 2)
    }
}
