import AppKit

enum StatusIcon: CaseIterable {
    case idle, recording, transcribing, problem, notice

    @MainActor
    init(_ controller: DictationController) {
        self = switch controller.state {
        case .recording: .recording
        case .transcribing: .transcribing
        case .idle, .askingPermission:
            if controller.problem != nil { .problem } else if controller.notice != nil { .notice } else { .idle }
        }
    }

    var symbolName: String {
        switch self {
        case .idle: "mic"
        case .recording: "record.circle.fill"
        case .transcribing: "ellipsis.circle"
        case .problem: "exclamationmark.triangle"
        case .notice: "checkmark.circle"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .idle: "Yapparrot"
        case .recording: "Yapparrot, recording"
        case .transcribing: "Yapparrot, transcribing"
        case .problem: "Yapparrot, there is a problem"
        case .notice: "Yapparrot, transcript copied"
        }
    }

    var image: NSImage? {
        let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel)
        // A template image would take the colour of the menu bar, and recording has to stand out.
        guard self == .recording else { return symbol }
        let image = symbol?.withSymbolConfiguration(.init(paletteColors: [.white, .systemRed]))
        image?.isTemplate = false
        image?.accessibilityDescription = accessibilityLabel
        return image
    }
}
