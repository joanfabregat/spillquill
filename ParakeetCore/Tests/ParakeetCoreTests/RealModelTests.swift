import Foundation
import Testing
@testable import ParakeetCore

/// Runs the model itself, so only when there is one. Also works in the iOS simulator, where it shows that the engine
/// runs on iOS, but neither how fast it is there nor how much memory it takes: the simulator has no Neural Engine.
///
///     PARAKEET_MODELS=FOLDER PARAKEET_RECORDING=FILE.wav PARAKEET_WORDS="a,few,words" swift test
///
/// The folder holds "parakeet-ultra-long". PARAKEET_STYLE is the folder of a style, for a recording that it writes differently. For the simulator, put TEST_RUNNER_ before each name and use xcodebuild.
struct RealModelTests {
    private static let settings = ProcessInfo.processInfo.environment

    @Test(.enabled(if: settings["PARAKEET_MODELS"] != nil))
    func transcribes() async throws {
        let runner = ParakeetRunner(directory: URL(filePath: Self.settings["PARAKEET_MODELS"]!), source: .ultra)
        #expect(runner.isDownloaded)
        let text = try await runner.transcribe(fileAt: URL(filePath: try #require(Self.settings["PARAKEET_RECORDING"])))
        print("Heard:", text)
        for word in (Self.settings["PARAKEET_WORDS"] ?? "").split(separator: ",") { #expect(text.contains(word)) }
    }

    /// Fetches all of it from the published address into PARAKEET_DOWNLOAD, a folder that does not have it yet.
    @Test(.enabled(if: settings["PARAKEET_DOWNLOAD"] != nil))
    func downloads() async throws {
        let folder = URL(filePath: Self.settings["PARAKEET_DOWNLOAD"]!).appending(path: "parakeet-ultra-long")
        let store = ModelStore(folder: folder, source: .ultra)
        #expect(!store.isComplete)
        try await store.download { _ in }
        #expect(store.isComplete)
    }

    @Test(.enabled(if: settings["PARAKEET_STYLE"] != nil))
    func switchesStyle() async throws {
        let runner = ParakeetRunner(directory: URL(filePath: try #require(Self.settings["PARAKEET_MODELS"])), source: .ultra)
        let recording = URL(filePath: try #require(Self.settings["PARAKEET_RECORDING"]))
        let style = URL(filePath: try #require(Self.settings["PARAKEET_STYLE"]))
        let standard = try await runner.transcribe(fileAt: recording)
        await runner.use(style: style)
        let styled = try await runner.transcribe(fileAt: recording)
        #expect(styled != standard)
        // The style stays chosen when the memory is given back.
        await runner.unload()
        #expect(try await runner.transcribe(fileAt: recording) == styled)
        #expect(await !runner.styleFailed)
        // Without the style, the model writes in its own.
        await runner.use(style: style.appending(path: "missing"))
        #expect(try await runner.transcribe(fileAt: recording) == standard)
        #expect(await runner.styleFailed)
        await runner.use(style: nil)
        #expect(await !runner.styleFailed)
        #expect(try await runner.transcribe(fileAt: recording) == standard)
    }
}
