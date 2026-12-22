import SwiftUI

/// One low row: the microphone in the middle, on iOS's own keyboard gray, with a few keys around it. Panels open above
/// the row, and the letters below it.
struct KeyboardView: View {
    let model: KeyboardModel

    var body: some View {
        VStack(spacing: 6) {
            switch model.panel {
            case .none: EmptyView()
            case .recents: RecentsPanel(model: model).padding(.horizontal, KeyboardModel.sidePadding)
            case .help: HelpPanel(model: model).padding(.horizontal, KeyboardModel.sidePadding)
            case .engine: EnginePanel(model: model).padding(.horizontal, KeyboardModel.sidePadding)
            }
            VStack(spacing: 0) {
                row.frame(height: KeyboardModel.rowHeight).padding(.horizontal, KeyboardModel.sidePadding)
                if model.showsLetters {
                    LetterKeys(typing: model.typing, metrics: model.metrics, isEnabled: !model.dictation.isBusy)
                        .frame(height: model.metrics.height)
                }
            }
        }
        .padding(.top, KeyboardModel.topPadding)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .foregroundStyle(Color.primary)
    }

    @ViewBuilder private var row: some View {
        let dictation = model.dictation
        if !model.hasFullAccess {
            // The letters work without it.
            HStack(spacing: 4) {
                if model.needsGlobe { Key(name: "Next keyboard", symbol: "globe") { model.nextKeyboard() } }
                if model.letterMode == .button { LettersButton(model: model) }
                Notice(symbol: "lock", text: "Dictation needs Full Access") {
                    Pill(title: model.panel == .help ? "Close" : "Show me how") { model.toggle(.help) }
                }
            }
        } else if let problem = dictation.problem {
            Notice(symbol: problem.isOffline ? "wifi.slash" : "exclamationmark.circle", text: problem.message) {
                if problem.canRetry { Pill(title: "Retry") { dictation.retry() } }
                Key(name: problem.canRetry ? "Discard" : "Close", symbol: problem.canRetry ? "trash" : "xmark") {
                    dictation.dismissProblem()
                }
            }
        } else {
            // Both sides take the same width, so the button stays in the middle.
            HStack(spacing: 4) {
                HStack(spacing: 4) {
                    if model.needsGlobe { Key(name: "Next keyboard", symbol: "globe") { model.nextKeyboard() } }
                    if dictation.isBusy {
                        Key(name: "Cancel", symbol: "xmark") { dictation.cancel() }
                    } else {
                        Key(name: "Recent texts", symbol: "clock.arrow.circlepath") { model.toggle(.recents) }
                        if model.letterMode == .button { LettersButton(model: model) }
                    }
                    if dictation.phase == .recording {
                        RecordingTime(seconds: dictation.seconds)
                        VoiceLine(dictation: dictation)
                    }
                }
                .frame(maxWidth: isCentered ? .infinity : nil, alignment: .leading)
                if isCentered {
                    MicrophoneButton(dictation: dictation)
                } else {
                    EngineOff(open: model.panel == .engine) { model.toggle(.engine) }
                }
                HStack(spacing: 4) {
                    if dictation.phase == .recording { VoiceLine(dictation: dictation) }
                    // The letters have their own.
                    if !model.showsLetters {
                        DeleteKey(model: model).opacity(dictation.isBusy ? 0.4 : 1).disabled(dictation.isBusy)
                        Key(name: "Return", symbol: "return") { model.newLine() }
                            .opacity(dictation.isBusy ? 0.4 : 1).disabled(dictation.isBusy)
                    }
                }
                .frame(maxWidth: isCentered ? .infinity : nil, alignment: .trailing)
            }
        }
    }

    /// The note in place of the microphone is wide, so it takes what the keys leave.
    private var isCentered: Bool { model.hasEngine || model.dictation.isBusy }
}

/// Shows and hides the letters.
private struct LettersButton: View {
    let model: KeyboardModel

    var body: some View {
        let isOpen = model.showsLetters
        Button { model.toggleLetters() } label: {
            Image(systemName: "keyboard")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(isOpen ? Color(uiColor: .systemBackground) : Color.primary)
                .frame(width: 44, height: 34)
                .background(isOpen ? Color.primary : .clear, in: .rect(cornerRadius: 10))
                .frame(height: KeyboardModel.rowHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOpen ? "Hide letters" : "Show letters")
    }
}

private struct RecordingTime: View {
    let seconds: Int

    var body: some View {
        Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.primary)
            .fixedSize()
            .padding(.trailing, 4)
            .accessibilityLabel("Recording, \(seconds) seconds")
    }
}

/// Beside the button, only while recording.
private struct VoiceLine: View {
    let dictation: Dictation

    var body: some View {
        InkLine(level: max(dictation.level, 0.15)).frame(height: 32)
    }
}

private struct MicrophoneButton: View {
    let dictation: Dictation

    var body: some View {
        Button(action: tap) {
            RecordButtonFace(state: face, diameter: 38)
                .frame(width: 56, height: KeyboardModel.rowHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(dictation.phase == .transcribing || dictation.phase == .starting)
        .accessibilityLabel(label)
    }

    private var face: RecordButtonFace.State {
        switch dictation.phase {
        case .idle: .ready
        case .starting, .recording: .recording
        case .transcribing: .writing
        }
    }

    private var label: String {
        switch dictation.phase {
        case .idle: "Start dictating"
        case .starting: "Starting"
        case .recording: "Stop and insert"
        case .transcribing: "Writing it down"
        }
    }

    private func tap() {
        switch dictation.phase {
        case .idle: dictation.start()
        case .recording: dictation.stop()
        case .starting, .transcribing: break
        }
    }
}

private struct Key: View {
    let name: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .regular))
                .frame(width: 44, height: KeyboardModel.rowHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

/// Deletes once on touch, then keeps deleting while held.
private struct DeleteKey: View {
    let model: KeyboardModel
    @State private var repeating: Task<Void, Never>?

    var body: some View {
        Image(systemName: "delete.left")
            .font(.system(size: 20, weight: .regular))
            .frame(width: 44, height: KeyboardModel.rowHeight)
            .contentShape(.rect)
            .onLongPressGesture(minimumDuration: .infinity, maximumDistance: 40, perform: {}) { pressing in
                repeating?.cancel()
                guard pressing else { return }
                model.delete()
                repeating = Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    while !Task.isCancelled {
                        model.delete()
                        try? await Task.sleep(for: .milliseconds(80))
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Delete")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.delete() }
    }
}

private struct Pill: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Ink.background)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Ink.honey, in: .capsule)
            .buttonStyle(.plain)
    }
}

/// A message in place of the keys, with what you can do about it.
private struct Notice<Actions: View>: View {
    let symbol: String
    let text: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 18))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .padding(.leading, 8)
        .accessibilityElement(children: .contain)
    }
}

private struct PanelHeader: View {
    let title: String
    let close: () -> Void

    var body: some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
            Spacer()
            Key(name: "Close", symbol: "xmark", action: close).frame(height: 40)
        }
        .frame(height: 40)
        .padding(.leading, 8)
    }
}

private struct RecentsPanel: View {
    let model: KeyboardModel

    var body: some View {
        VStack(spacing: 6) {
            PanelHeader(title: "Tap one to insert it again") { model.panel = .none }
            VStack(spacing: 0) {
                if model.recents.isEmpty {
                    Text("Your dictated texts appear here.")
                        .font(.subheadline).foregroundStyle(Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                ForEach(Array(model.recents.enumerated()), id: \.element.id) { index, transcript in
                    if index > 0 { Color.secondary.opacity(0.25).frame(height: 1) }
                    Button { model.insertAgain(transcript) } label: {
                        HStack(spacing: 12) {
                            Text(transcript.text)
                                .font(Ink.words(17)).foregroundStyle(Color.primary)
                                .lineLimit(1).truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(transcript.createdAt, format: .relative(presentation: .named))
                                .font(.caption).foregroundStyle(Color.secondary)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 49)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Color(uiColor: .tertiarySystemBackground), in: .rect(cornerRadius: 14))
        }
    }
}

/// The keyboard cannot open the app or Settings, so it says how to get there.
private struct HelpPanel: View {
    let model: KeyboardModel

    var body: some View {
        VStack(spacing: 6) {
            PanelHeader(title: "Turn on Full Access") { model.panel = .none }
            VStack(spacing: 0) {
                step(1, "Open the SpillQuill app")
                Color.secondary.opacity(0.25).frame(height: 1)
                step(2, "Tap Settings, then Keyboard")
                Color.secondary.opacity(0.25).frame(height: 1)
                step(3, "Turn on Allow Full Access")
            }
            .background(Color(uiColor: .tertiarySystemBackground), in: .rect(cornerRadius: 14))
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.bold)).foregroundStyle(Ink.background)
                .frame(width: 24, height: 24).background(Ink.honey, in: .circle)
            Text(text).font(.subheadline).foregroundStyle(Color.primary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: 43)
    }
}

/// In place of the microphone when the keyboard has no online engine, for example after setting up with Parakeet
/// alone. It stays in the middle, and tapping it says how to turn dictation on.
private struct EngineOff: View {
    let open: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "mic.slash").font(.system(size: 16, weight: .semibold))
                Text("Needs an online engine").font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(Color.secondary)
            .padding(.leading, 10).padding(.trailing, 14)
            .frame(height: 36)
            .background(Color.secondary.opacity(open ? 0.3 : 0.18), in: .capsule)
            .frame(maxWidth: .infinity, minHeight: KeyboardModel.rowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dictation is off: the keyboard needs an online engine")
        .accessibilityHint("Shows how to turn it on")
    }
}

/// How to give the keyboard an online engine. The keyboard cannot open the app, so it gives the steps.
private struct EnginePanel: View {
    let model: KeyboardModel

    var body: some View {
        VStack(spacing: 6) {
            PanelHeader(title: "Dictate here with an online engine") { model.panel = .none }
            VStack(alignment: .leading, spacing: 0) {
                Text("Parakeet works only inside SpillQuill: iOS gives keyboards too little memory for it.")
                    .font(.footnote).foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .frame(height: 58, alignment: .center)
                Color.secondary.opacity(0.25).frame(height: 1)
                step(1, "Open the SpillQuill app")
                Color.secondary.opacity(0.25).frame(height: 1)
                step(2, "Tap Settings, then Speech to Text")
                Color.secondary.opacity(0.25).frame(height: 1)
                step(3, "Add a key, and pick it “In the keyboard”")
            }
            .background(Color(uiColor: .tertiarySystemBackground), in: .rect(cornerRadius: 14))
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.bold)).foregroundStyle(Ink.background)
                .frame(width: 24, height: 24).background(Ink.honey, in: .circle)
            Text(text).font(.subheadline).foregroundStyle(Color.primary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: 43)
    }
}
