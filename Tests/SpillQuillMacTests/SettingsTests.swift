import AVFoundation
import Testing
import SpillQuillCore
@testable import SpillQuillMac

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
        let model = APIKeyModel(store: store, test: { _, _ in }, onSave: { _ in didSave = true })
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
        let model = APIKeyModel(store: store, test: { _, _ in throw FakeError() })
        model.draft = "new-key"
        await model.testAndSave()
        #expect(store.key == "old-key")
        #expect(model.hasSavedKey)
        #expect(model.status == .failed("It went wrong."))
        model.remove()
        #expect(store.key == nil)
        #expect(!model.hasSavedKey)
    }

    @Test func microsoftNeedsARegion() async {
        var saved = ""
        let model = APIKeyModel(vendor: .microsoft, store: store, test: { _, _ in }, onSave: { saved = $0 })
        model.draft = "key"
        #expect(model.region == .none)
        #expect(!model.canSave)
        model.region = .region("westeurope")
        await model.testAndSave()
        #expect(saved == "westeurope")

        model.draft = "key"
        model.region = .custom
        #expect(!model.canSave)
        model.customEndpoint = " https://mine.cognitiveservices.azure.com "
        await model.testAndSave()
        #expect(saved == "https://mine.cognitiveservices.azure.com")

        func region(_ endpoint: String) -> APIKeyModel.RegionChoice {
            APIKeyModel(vendor: .microsoft, store: store, endpoint: endpoint, test: { _, _ in }).region
        }
        #expect(region("swedencentral") == .region("swedencentral"))
        #expect(region(saved) == .custom)
        #expect(MicrosoftRegion.all.allSatisfy { MicrosoftTranscriber.address(from: $0.id) != nil })
    }

    @Test func saysWhichServicesAreSetUp() async {
        let choice = VendorChoice(ready: [.openAI], defaults: storage.defaults)
        let openAI = APIKeyModel(store: FakeKeyStore(), test: { _, _ in })
        let google = APIKeyModel(vendor: .google, store: store, test: { _, _ in }, onSave: { _ in choice.add(.google) })
        let setup = VendorSetup(
            settings: AppSettings(defaults: storage.defaults), choice: choice, apiKeys: [openAI, google], parakeet: nil
        )
        #expect(setup.vendors == [.openAI, .google])
        #expect(setup.vendors.map(setup.state) == [.inUse, .missing])
        google.draft = "key"
        await google.testAndSave()
        #expect(setup.vendors.map(setup.state) == [.inUse, .ready])
        choice.select(.google)
        #expect(setup.vendors.map(setup.state) == [.ready, .inUse])
    }

    @Test func suggestsAndFindsLanguages() {
        let settings = AppSettings(defaults: storage.defaults)
        let form = LanguagesForm(settings: settings, macLanguages: ["en-US", "fr-US", "fr-FR"])
        #expect(form.choices == ["en", "fr"])
        form.add("en")
        #expect(settings.languages == ["en"])
        #expect(form.choices == ["fr"])
        form.query = "españ"
        #expect(form.choices == ["es"])
        form.addFirstMatch()
        #expect(settings.languages == ["en", "es"])
        #expect(form.query.isEmpty)
        form.addFirstMatch()
        form.remove("en")
        #expect(settings.languages == ["es"])
        #expect(form.errorMessage == nil)
    }

    @Test func editsAReplacement() throws {
        let settings = AppSettings(defaults: storage.defaults)
        let form = ReplacementsForm(settings: settings)
        form.draft.heard = "spill quill"
        form.draft.wanted = "SpillQuill"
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
