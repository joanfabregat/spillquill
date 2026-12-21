import Observation
import ServiceManagement

/// What macOS currently allows the app to do. Changes happen in System Settings, so it has to be refreshed.
@MainActor
@Observable
final class SystemStatus {
    enum Permission { case microphone, accessibility }

    private(set) var microphone = MicrophoneStatus.undecided
    private(set) var canPaste = false
    private(set) var macOSUsesGlobeKey = true
    private(set) var loginItem = SMAppService.Status.notRegistered
    private(set) var loginItemError: String?

    private let access: any MicrophoneAccess
    private let isAccessibilityAllowed: @MainActor () -> Bool

    init(
        access: any MicrophoneAccess = SystemMicrophone(),
        isAccessibilityAllowed: @escaping @MainActor () -> Bool = { Edition.isAccessibilityAllowed }
    ) {
        self.access = access
        self.isAccessibilityAllowed = isAccessibilityAllowed
    }

    /// What this edition needs and does not have yet.
    var missing: [Permission] {
        (microphone == .allowed ? [] : [.microphone]) + (Edition.usesAccessibility && !canPaste ? [.accessibility] : [])
    }

    func refresh() {
        microphone = access.status
        canPaste = isAccessibilityAllowed()
        macOSUsesGlobeKey = GlobeKeySetting.isUsedByMacOS
        loginItem = SMAppService.mainApp.status
    }

    /// macOS only asks once. After that, the user has to go to System Settings.
    func allowMicrophone(fix: @MainActor (Problem.Remedy) -> Void) {
        guard microphone == .undecided else { return fix(.microphonePermission) }
        Task {
            _ = await access.request()
            refresh()
        }
    }

    func setLaunchAtLogin(_ isOn: Bool) {
        loginItemError = nil
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            // Registering also throws when the user still has to approve it, which has its own message.
            if SMAppService.mainApp.status != .requiresApproval {
                loginItemError = "This could not be changed. \(error.localizedDescription)"
            }
        }
        refresh()
    }
}
