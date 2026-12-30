import CryptoKit
import Foundation
import ParakeetCore
import Testing
import SpillQuillCore
@testable import SpillQuillMac

@MainActor
struct CorrectionModelTests {
    private let storage = TemporaryDefaults()

    private func make(_ engine: FakeModel, isOn: Bool = false) -> (CorrectionModel, AppSettings) {
        let settings = AppSettings(defaults: storage.defaults)
        settings.setCorrectsText(isOn)
        return (CorrectionModel(engine: engine, settings: settings), settings)
    }

    private func calls(_ engine: FakeModel) -> [String] { engine.calls.withLock { $0 } }

    @Test func downloadsNothingUntilTurnedOn() async {
        let engine = FakeModel()
        let (model, settings) = make(engine)
        model.start()
        #expect(model.status == .off && !model.isOn)
        #expect(calls(engine).isEmpty)

        model.turnOn()
        #expect(!settings.correctsText)
        #expect(await eventually { model.isOn })
        #expect(settings.correctsText)
        #expect(calls(engine) == ["download"])
    }

    @Test func keepsTheDownloadWhenTurnedOff() async {
        let engine = FakeModel(isDownloaded: true)
        let (model, settings) = make(engine, isOn: true)
        model.start()
        #expect(model.isOn)
        #expect(await eventually { calls(engine) == ["prepare"] })
        model.turnOff()
        #expect(model.status == .ready && !settings.correctsText)
        #expect(await eventually { calls(engine) == ["prepare", "unload"] })
        model.turnOn()
        #expect(model.isOn)
        #expect(await eventually { calls(engine) == ["prepare", "unload", "prepare"] })
    }

    @Test func removingTurnsItOff() async {
        let engine = FakeModel(isDownloaded: true)
        let (model, settings) = make(engine, isOn: true)
        await model.remove()
        #expect(model.status == .off && !settings.correctsText)
        #expect(calls(engine) == ["delete"])
    }

    @Test func isOffWhenTheModelIsGone() {
        let (model, settings) = make(FakeModel(), isOn: true)
        #expect(!model.isOn && !settings.correctsText)
    }

    @Test func staysOffWhenTheDownloadFailsOrIsCancelled() async {
        let (failing, settings) = make(FakeModel { throw FakeError() })
        failing.turnOn()
        #expect(await eventually { failing.status == .failed("SpillCheck could not be set up. It went wrong.") })
        #expect(!settings.correctsText)

        let engine = FakeModel(steps: [0.5]) { try await Task.sleep(for: .seconds(60)) }
        let (model, _) = make(engine)
        model.turnOn()
        #expect(await eventually { model.status == .downloading(0.5) })
        model.cancel()
        #expect(await eventually { model.status == .off })
        #expect(calls(engine) == ["download", "delete"])
        #expect(!settings.correctsText)
    }

    @Test func namesTheLanguages() {
        #expect(CorrectionSettings.languageNames == "English and French")
    }
}

/// Only the files. The model itself is far too large for a test.
struct CorrectionEngineTests {
    private let directory = TemporaryDirectory()

    @Test func neverUsesAnotherFile() async throws {
        guard #available(macOS 27.2, *) else { return }
        let checksum = SHA256.hash(data: Data("model".utf8)).map { String(format: "%02x", $0) }.joined()
        let source = ModelSource(
            folder: URL(string: "https://example.com/model")!, files: [.init(path: "a/b", size: 5, sha256: checksum)]
        )
        let engine = CorrectionEngine(directory: directory.url, source: source) { url, _ in
            #expect(url.absoluteString == "https://example.com/model/a/b")
            let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try Data("wrong".utf8).write(to: file)
            return file
        }
        #expect(!engine.isDownloaded)
        await #expect(throws: CocoaError.self) { try await engine.download { _ in } }
        #expect(!engine.isDownloaded)
        try await engine.delete()
        #expect(!FileManager.default.fileExists(atPath: directory.url.appending(path: "spillcheck").path))
    }
}

struct TokenizerTests {
    private let directory = TemporaryDirectory()

    /// The 256 single bytes in the order of their letters, then `merges`, then one mark.
    private func tokenizer(merges: [(String, String)]) throws -> Tokenizer {
        let visible = [33...126, 161...172, 174...255].flatMap { $0 }
        let hidden = (0...255).filter { !visible.contains($0) }
        let letters = (visible + hidden.indices.map { 256 + $0 }).map { String(Unicode.Scalar(UInt32($0))!) }
        var vocabulary = Dictionary(uniqueKeysWithValues: letters.enumerated().map { ($1, $0) })
        for (left, right) in merges { vocabulary[left + right] = vocabulary.count }
        let file: [String: Any] = [
            "added_tokens": [["id": 1000, "content": "<|end|>"]],
            "model": ["vocab": vocabulary, "merges": merges.map { [$0, $1] }],
        ]
        try FileManager.default.createDirectory(at: directory.url, withIntermediateDirectories: true)
        let url = directory.url.appending(path: "tokenizer.json")
        try JSONSerialization.data(withJSONObject: file).write(to: url)
        return try Tokenizer(contentsOf: url)
    }

    @Test func mergesInOrder() throws {
        let tokenizer = try tokenizer(merges: [("h", "e"), ("l", "l"), ("he", "ll"), ("Ġ", "h"), ("Ġh", "e")])
        // "Ġ" stands for a space. "he" comes before " h", so the space stays alone.
        let space = tokenizer.encode(" ")
        #expect(tokenizer.encode("hell") == [258])
        #expect(tokenizer.encode("hell hell<|end|>") == [258] + space + [258, 1000])
        // Not across words, and the capital is another letter.
        #expect(tokenizer.encode("h'e").count == 3)
        #expect(tokenizer.encode("HEll").last == 257)
    }

    @Test(arguments: ["Hello, it's 10:30.\n\nBye", "L’été à Zürich 👍🏽", "明日の会議 <|end|>", ""])
    func putsTheTextBackTogether(text: String) throws {
        let tokenizer = try tokenizer(merges: [("l", "l")])
        #expect(tokenizer.decode(tokenizer.encode(text)) == text)
    }

    @Test func composesAccents() throws {
        let tokenizer = try tokenizer(merges: [])
        #expect(tokenizer.encode("e\u{301}") == tokenizer.encode("\u{E9}"))
    }
}
