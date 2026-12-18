import Observation
import SpillQuillCore

/// Where the user is in the four steps of the first launch.
@MainActor
@Observable
final class SetupFlow {
    enum Step: Int, CaseIterable {
        case services = 1, permissions, key, trial
    }

    private(set) var step = Step.services
    private(set) var asksForService = false
    /// What was dictated in the last step.
    var trialText = ""

    let vendors: VendorSetup
    private let shortcut: GlobalShortcut

    init(vendors: VendorSetup, shortcut: GlobalShortcut) {
        self.vendors = vendors
        self.shortcut = shortcut
    }

    /// A download that is still running counts, because it goes on during the next steps.
    var hasService: Bool { !vendors.choice.ready.isEmpty || vendors.parakeet?.isWorking == true }

    /// Cleared as soon as there is a service.
    var showsServiceMessage: Bool { asksForService && !hasService }

    func goOn() {
        if step == .services, !hasService { return asksForService = true }
        skip()
    }

    func skip() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        step = next
        if step == .key { shortcut.suggestGlobe() }
    }

    func goBack() {
        asksForService = false
        step = Step(rawValue: step.rawValue - 1) ?? step
    }
}
