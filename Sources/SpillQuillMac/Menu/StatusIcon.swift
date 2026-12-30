import AppKit

enum StatusIcon: CaseIterable {
    case idle, recording, transcribing, problem, notice
    /// Parakeet transcribed the last dictation because the chosen vendor could not be reached.
    case byParakeet

    @MainActor
    init(_ controller: DictationController) {
        self = switch controller.state {
        case .recording: .recording
        // The same dots go on, because a correction hardly takes any time.
        case .transcribing, .correcting: .transcribing
        case .idle, .askingPermission:
            if controller.problem != nil {
                .problem
            } else if controller.standIn == .parakeet {
                .byParakeet
            } else if controller.notice != nil {
                .notice
            } else {
                .idle
            }
        }
    }

    var symbolName: String? {
        switch self {
        case .idle: "mic.fill"
        case .recording, .transcribing, .byParakeet: nil
        case .problem: "exclamationmark.triangle"
        case .notice: "checkmark.circle"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .idle: "SpillQuill"
        case .recording: "SpillQuill, recording"
        case .transcribing: "SpillQuill, transcribing"
        case .problem: "SpillQuill, there is a problem"
        case .notice: "SpillQuill, transcript copied"
        case .byParakeet: "SpillQuill, transcribed by Parakeet"
        }
    }

    /// The animated picture that replaces the symbol while something is going on.
    var capsule: (any Capsule)? {
        switch self {
        case .recording: Waveform()
        case .transcribing: WaitingDots()
        case .byParakeet: CapsuleLabel(text: "by Parakeet")
        case .idle, .problem, .notice: nil
        }
    }

    /// Nil for the icons that have a capsule instead.
    var image: NSImage? {
        // Larger than the default, which looks lost next to the icons of macOS.
        symbolName.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: accessibilityLabel) }?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
    }
}
