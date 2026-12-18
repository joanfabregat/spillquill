import SpillQuillCore
import Testing
@testable import SpillQuillMac

@MainActor
struct SetupTests {
    private let storage = TemporaryDefaults()
    private let hotKeys = FakeHotKeys()
    private let shortcut: GlobalShortcut

    init() {
        shortcut = GlobalShortcut(defaults: storage.defaults, hotKeys: hotKeys)
        shortcut.activate()
    }

    private func makeFlow(
        ready: Set<Vendor> = [], model: FakeModel = FakeModel()
    ) -> (flow: SetupFlow, choice: VendorChoice, parakeet: ParakeetModel) {
        let choice = VendorChoice(ready: ready, defaults: storage.defaults)
        let parakeet = ParakeetModel(engine: model, choice: choice)
        let vendors = VendorSetup(
            settings: AppSettings(defaults: storage.defaults), choice: choice, apiKeys: [], parakeet: parakeet
        )
        return (SetupFlow(vendors: vendors, shortcut: shortcut), choice, parakeet)
    }

    @Test func asksForAServiceFirst() {
        let (flow, choice, _) = makeFlow()
        #expect(!flow.showsServiceMessage)
        flow.goOn()
        #expect(flow.step == .services)
        #expect(flow.showsServiceMessage)
        choice.add(.openAI)
        #expect(!flow.showsServiceMessage)
        flow.goOn()
        #expect(flow.step == .permissions)
        flow.goOn()
        #expect(flow.step == .key)
        flow.goOn()
        flow.goOn()
        #expect(flow.step == .trial)
        flow.goBack()
        #expect(flow.step == .key)
    }

    @Test func canBeSkipped() {
        let (flow, _, _) = makeFlow()
        flow.skip()
        #expect(flow.step == .permissions)
    }

    @Test func knowsWhichPermissionsAreMissing() {
        let access = FakeMicrophone()
        access.status = .undecided
        hotKeys.isAccessibilityAllowed = false
        let system = SystemStatus(access: access, isAccessibilityAllowed: { [hotKeys] in hotKeys.isAccessibilityAllowed })
        system.refresh()
        #expect(system.missing == (Edition.usesAccessibility ? [.microphone, .accessibility] : [.microphone]))
        access.status = .allowed
        system.refresh()
        #expect(system.missing == (Edition.usesAccessibility ? [.accessibility] : []))
        hotKeys.isAccessibilityAllowed = true
        system.refresh()
        #expect(system.missing.isEmpty)
    }

    @Test func goesOnWhileParakeetDownloads() async {
        let (flow, _, parakeet) = makeFlow(model: FakeModel { try await Task.sleep(for: .seconds(60)) })
        parakeet.turnOn()
        flow.goOn()
        #expect(flow.step == .permissions)
        parakeet.cancel()
    }

    #if FullEdition
    @Test func suggestsTheGlobeKey() {
        let (flow, _, _) = makeFlow(ready: [.openAI])
        flow.goOn()
        flow.goOn()
        #expect(shortcut.current == .globe)
    }

    /// Until then, the usual shortcut works.
    @Test func globeKeyWaitsForThePermission() {
        hotKeys.isAccessibilityAllowed = false
        let (flow, _, _) = makeFlow(ready: [.openAI])
        flow.goOn()
        flow.goOn()
        #expect(shortcut.chosen == .globe)
        #expect(Array(hotKeys.registered.values) == [.standard])
        hotKeys.isAccessibilityAllowed = true
        shortcut.activate()
        #expect(Array(hotKeys.registered.values) == [.globe])
    }

    @Test func suggestsTheGlobeKeyOnlyOnce() {
        hotKeys.isAccessibilityAllowed = false
        let (flow, _, _) = makeFlow(ready: [.openAI])
        flow.goOn()
        flow.goOn()
        shortcut.change(to: .standard)
        flow.goBack()
        flow.goOn()
        #expect(shortcut.chosen == .standard)
    }
    #else
    @Test func storeEditionKeepsTheShortcut() {
        let (flow, _, _) = makeFlow(ready: [.openAI])
        flow.goOn()
        flow.goOn()
        #expect(shortcut.chosen == .standard)
        #expect(shortcut.errorMessage == nil)
    }
    #endif
}
