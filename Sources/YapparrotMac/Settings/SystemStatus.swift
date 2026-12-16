import ApplicationServices
import Observation
import ServiceManagement

/// What macOS currently allows the app to do. Changes happen in System Settings, so it has to be refreshed.
@MainActor
@Observable
final class SystemStatus {
    private(set) var microphone = MicrophoneStatus.undecided
    private(set) var canPaste = false
    private(set) var loginItem = SMAppService.Status.notRegistered
    private(set) var loginItemError: String?

    func refresh() {
        microphone = SystemMicrophone().status
        canPaste = AXIsProcessTrusted()
        loginItem = SMAppService.mainApp.status
    }

    func requestMicrophone() async {
        _ = await SystemMicrophone().request()
        refresh()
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
