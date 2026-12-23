import AVFoundation
import Testing
import SpillQuillCore
@testable import SpillQuillMac

final class FakeKeyStore: APIKeyStoring, @unchecked Sendable {
    var key: String?
    func read() throws -> String? { key }
    func save(_ key: String) throws { self.key = key }
    func delete() throws { key = nil }
}

@MainActor
struct SettingsTests {
    private let store = FakeKeyStore()
    private let storage = TemporaryDefaults()

    @Test func saysWhenItLastSynced() {
        let date = Date(timeIntervalSince1970: 10 * 60 * 60)
        func status(available: Bool = true, syncing: Bool = false, last: Date?, now: Date) -> String {
            SyncSettings.status(isAvailable: available, isSyncing: syncing, lastSynced: last, now: now)
        }
        #expect(status(last: nil, now: date) == "Not synced yet on this Mac.")
        #expect(status(last: date, now: date).hasPrefix("Last synced today at "))
        let nextWeek = date.addingTimeInterval(7 * 24 * 60 * 60)
        #expect(status(last: date, now: nextWeek).hasPrefix("Last synced on "))
        #expect(status(syncing: true, last: date, now: date) == "Syncing…")
        #expect(status(available: false, last: date, now: date) == "This Mac is not signed in to iCloud.")
    }

    @Test func remembersHowManyTranscriptsToKeep() throws {
        let directory = try TemporaryDirectory()
        #expect(HistoryForm.savedLimit(in: storage.defaults) == HistoryStore.defaultLimit)
        let form = HistoryForm(history: HistoryStore(directory: directory.url), defaults: storage.defaults)
        form.setLimit(25)
        #expect(form.limit == 25)
        #expect(HistoryForm.savedLimit(in: storage.defaults) == 25)
        storage.defaults.set(7, forKey: "historyLimit")
        #expect(HistoryForm.savedLimit(in: storage.defaults) == HistoryStore.defaultLimit)
    }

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

    @Test func asksBeforeSendingAnythingToANewService() async {
        var tests = 0
        let model = APIKeyModel(store: store, test: { _, _ in await MainActor.run { tests += 1 } })
        await model.submit()
        #expect(!model.asksToSend)
        model.draft = "key"
        await model.submit()
        #expect(model.asksToSend)
        #expect(tests == 0 && store.key == nil)

        // What the Allow button does.
        model.asksToSend = false
        await model.testAndSave()
        #expect(store.key == "key")

        // The user already agreed, so a new key needs no second question.
        model.draft = "new-key"
        await model.submit()
        #expect(!model.asksToSend)
        #expect(store.key == "new-key")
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
        // The most accurate first.
        #expect(setup.vendors == [.google, .openAI])
        #expect(setup.vendors.map(setup.state) == [.missing, .inUse])
        google.draft = "key"
        await google.testAndSave()
        #expect(setup.vendors.map(setup.state) == [.ready, .inUse])
        choice.select(.google)
        #expect(setup.vendors.map(setup.state) == [.inUse, .ready])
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
        form.restore(try #require(form.removals.all.last))
        #expect(settings.replacements == [saved])
        #expect(form.removals.all.isEmpty)
    }

    @Test func addsAListOfTerms() {
        let form = VocabularyForm(settings: AppSettings(defaults: storage.defaults))
        form.term = "Juniper"
        form.add()
        form.term = " Helm, argo;Grafana ,, Helm, juniper"
        form.add()
        #expect(Set(form.terms) == ["Helm", "argo", "Grafana", "Juniper"])
        #expect(form.terms.count == 4)
        #expect(form.term.isEmpty)
        #expect(form.errorMessage == nil)
    }

    @Test func addsAPastedListAtOnce() {
        let form = VocabularyForm(settings: AppSettings(defaults: storage.defaults))
        form.term = "Helm, Argo"
        form.termChanged()
        #expect(form.terms.isEmpty)
        form.term = "Helm\r\nArgo\n"
        form.termChanged()
        #expect(form.terms == ["Helm", "Argo"])
        #expect(form.recent == ["Helm", "Argo"])
    }

    @Test func keepsRefusedTermsInTheField() {
        let form = VocabularyForm(settings: AppSettings(defaults: storage.defaults))
        form.term = "Helm, a<b, Argo"
        form.add()
        form.termChanged()
        #expect(form.terms == ["Helm", "Argo"])
        #expect(form.term == "a<b")
        #expect(form.errorMessage == SettingsError.termHasForbiddenCharacters.localizedDescription)
        form.term = "ab"
        form.termChanged()
        #expect(form.errorMessage == nil)
    }

    @Test func saysWhenATermIsKnown() {
        let form = VocabularyForm(settings: AppSettings(defaults: storage.defaults))
        for term in ["Helm", "helm"] {
            form.term = term
            form.add()
            form.termChanged()
        }
        #expect(form.terms == ["Helm"])
        #expect(form.errorMessage?.contains("“Helm”") == true)
    }

    @Test func putsRemovedTermsBackInAnyOrder() {
        let form = VocabularyForm(settings: AppSettings(defaults: storage.defaults))
        form.term = "one, two, three"
        form.add()
        form.remove("two")
        form.remove("one")
        let removals = form.removals.all
        #expect(removals.map(\.item) == ["two", "one"])
        for removal in removals.reversed() + removals { form.restore(removal) }
        #expect(form.terms == ["one", "two", "three"])
        #expect(form.removals.all.isEmpty)
    }

    @Test func tagsStartANewLineWhenFull() {
        let sizes = [40, 50, 30, 100].map { CGSize(width: $0, height: 20) }
        let arranged = TagLayout.arrange(sizes, width: 100, spacing: 8)
        #expect(arranged.frames.map(\.origin) == [(0, 0), (48, 0), (0, 28), (0, 56)].map { CGPoint(x: $0.0, y: $0.1) })
        #expect(arranged.size == CGSize(width: 100, height: 76))
    }
}
