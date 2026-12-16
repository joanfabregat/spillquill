import AVFoundation
import Testing
import YapparrotCore
@testable import YapparrotMac

private final class FakeKeyStore: APIKeyStoring, @unchecked Sendable {
    var key: String?
    func read() throws -> String? { key }
    func save(_ key: String) throws { self.key = key }
    func delete() throws { key = nil }
}

@MainActor
struct SettingsTests {
    private let store = FakeKeyStore()
    private let storage = TemporaryDefaults()

    @Test func savesAKeyThatWorks() async {
        var didSave = false
        let model = APIKeyModel(store: store, test: { _ in }, onSave: { didSave = true })
        #expect(!model.hasSavedKey)
        #expect(!model.canSave)
        model.draft = " test-key \n"
        await model.testAndSave()
        #expect(store.key == "test-key")
        #expect(model.draft.isEmpty)
        #expect(model.hasSavedKey)
        #expect(model.status == .saved)
        #expect(didSave)
    }

    @Test func keepsTheOldKeyWhenTheNewOneFails() async {
        store.key = "old-key"
        let model = APIKeyModel(store: store, test: { _ in throw FakeError() })
        model.draft = "new-key"
        await model.testAndSave()
        #expect(store.key == "old-key")
        #expect(model.hasSavedKey)
        #expect(model.status == .failed("It went wrong."))
        model.remove()
        #expect(store.key == nil)
        #expect(!model.hasSavedKey)
    }

    @Test func readsLanguagesSeparatedByCommas() {
        let settings = AppSettings(defaults: storage.defaults)
        let form = LanguagesForm(settings: settings)
        #expect(!form.hasChanges)
        form.text = " EN,fr , ,"
        #expect(form.hasChanges)
        form.save()
        #expect(settings.languages == ["en", "fr"])
        #expect(form.text == "en, fr")
        #expect(form.errorMessage == nil)
    }

    @Test func editsAReplacement() throws {
        let settings = AppSettings(defaults: storage.defaults)
        let form = ReplacementsForm(settings: settings)
        form.draft.heard = "yap parrot"
        form.draft.wanted = "Yapparrot"
        form.save()
        #expect(form.draft.heard.isEmpty)
        let saved = try #require(form.replacements.first)
        form.edit(saved)
        #expect(form.isEditing)
        form.remove(saved)
        #expect(!form.isEditing)
        #expect(form.draft.heard.isEmpty)
        #expect(settings.replacements.isEmpty)
    }

    /// Writes silence with the recorder's settings, so no microphone is involved.
    @Test func audioFormatIsSupportedAndSmall() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let file = try AVAudioFile(forWriting: url, settings: AudioRecorder.format)
            let frames = AVAudioFrameCount(file.processingFormat.sampleRate * 2)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
            buffer.frameLength = frames
            try file.write(from: buffer)
        }
        #expect(abs(AudioRecorder.length(of: url) - 2) < 0.2)
        #expect(AudioRecorder.length(of: URL(filePath: "/dev/null")) == 0)
    }
}
