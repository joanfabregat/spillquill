import Foundation
import SpillQuillCore

/// Something the user should know about, in plain words.
struct Problem: Equatable {
    /// Where the user can fix it. Problems with a remedy are also shown as an alert.
    enum Remedy {
        case vendorSettings, shortcutSettings, microphonePermission, accessibilityPermission

        var buttonTitle: String {
            switch self {
            case .vendorSettings, .shortcutSettings: "Open Settings"
            case .microphonePermission, .accessibilityPermission: "Open System Settings"
            }
        }
    }

    let title: String
    let message: String
    var remedy: Remedy?
}

extension Problem {
    static let missingKey = Problem(
        title: "Set up transcription first",
        message: "SpillQuill needs a service to turn speech into text. Choose one in Settings. Nothing was recorded.",
        remedy: .vendorSettings
    )
    static let microphoneDenied = Problem(
        title: "SpillQuill cannot use the microphone",
        message: "Allow SpillQuill under Privacy & Security > Microphone in System Settings, then try again.",
        remedy: .microphonePermission
    )
    static let accessibilityMissing = Problem(
        title: "The text is on the clipboard",
        message: "SpillQuill needs the Accessibility permission to paste for you. Until you allow it, "
            + "press Command-V to paste. If SpillQuill is already in the list, remove it and add it again.",
        remedy: .accessibilityPermission
    )
    static let pasteFailed = Problem(
        title: "The text is on the clipboard",
        message: "SpillQuill could not paste the text. It is on the clipboard: press Command-V to paste it."
    )
    static let stoppedEarly = Problem(
        title: "The recording stopped early",
        message: "The recording stopped by itself. Only the part before that was transcribed. Check your microphone."
    )
    static let nothingRecorded = Problem(
        title: "Nothing was recorded",
        message: "The recording stopped by itself and there was nothing to keep. Check your microphone and try again."
    )
    static let macWentToSleep = Problem(
        title: "The recording stopped",
        message: "The recording stopped because the Mac went to sleep. The audio was kept: you can retry it."
    )

    static func shortcut(_ message: String) -> Problem {
        Problem(title: "The shortcut does not work", message: message, remedy: .shortcutSettings)
    }

    static func cannotRecord(_ error: any Error) -> Problem {
        Problem(title: "Recording did not start", message: error.localizedDescription)
    }

    static func transcriptionFailed(_ error: any Error) -> Problem {
        let needsKey = switch (error as? VendorError)?.reason ?? error as? TranscriptionError {
        case .missingAPIKey, .invalidAPIKey, .invalidEndpoint, .modelProblem: true
        default: false
        }
        return Problem(
            title: "The transcription failed",
            message: error.localizedDescription,
            remedy: needsKey ? .vendorSettings : nil
        )
    }
}
