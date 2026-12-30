import Observation
import SwiftUI
import SpillQuillCore

@MainActor
@Observable
final class TranscriptsModel {
    private(set) var copiedID: Transcript.ID?

    private let history: HistoryStore
    private let recordings: RecordingStore
    private let copyText: @MainActor (String) -> Void
    let retry: @MainActor (Recording) -> Void
    let discard: @MainActor (Recording) -> Void

    init(
        history: HistoryStore, recordings: RecordingStore, copy: @escaping @MainActor (String) -> Void,
        retry: @escaping @MainActor (Recording) -> Void, discard: @escaping @MainActor (Recording) -> Void
    ) {
        self.history = history
        self.recordings = recordings
        copyText = copy
        self.retry = retry
        self.discard = discard
    }

    var entries: [TranscriptEntry] { TranscriptEntry.list(history.transcripts, failed: recordings.pending) }

    /// - Parameter text: the version that is shown.
    func copy(_ transcript: Transcript, _ text: String) {
        copyText(text)
        copiedID = transcript.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copiedID == transcript.id { copiedID = nil }
        }
    }
}

/// The transcripts as cards, newest first, under this week's numbers.
struct TranscriptsView: View {
    let model: TranscriptsModel
    @Bindable var window: WindowModel
    @Bindable var history: HistoryForm
    let statistics: StatisticsModel
    let shortcut: GlobalShortcut

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) { RecordDock(window: window, shortcut: shortcut) }
            .confirmationDialog("Clear the history?", isPresented: $history.asksToClear) {
                Button("Clear History", role: .destructive, action: history.clear)
            } message: {
                Text("The saved transcripts will be deleted. This cannot be undone.")
            }
    }

    @ViewBuilder private var content: some View {
        if model.entries.isEmpty {
            ContentUnavailableView {
                Label("No transcripts yet", systemImage: "waveform")
            } description: {
                Text("Click the microphone below to dictate here. Anywhere else, hold \(shortcut.current.textInSentence) "
                    + "and speak, then let go.")
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !statistics.isEmpty {
                        StatisticsCard(report: UsageReport(statistics.entries, period: .week)) {
                            withAnimation { window.showsStatistics.toggle() }
                        }
                        .padding(.bottom, 6)
                    }
                    ForEach(WindowModel.days(model.entries), id: \.title) { day in
                        Text(day.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                            .padding(.top, 6)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(day.entries) { entry in
                            switch entry {
                            case .transcript(let transcript): card(transcript)
                            case .failed(let recording): card(recording)
                            }
                        }
                    }
                    footer
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
        }
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline) {
            NoteText("SpillQuill keeps the latest \(history.limit) transcripts, on this Mac only. You can change that "
                + "in Settings, under Privacy.")
            Spacer()
            Button("Clear History…", role: .destructive) { history.asksToClear = true }
                .buttonStyle(.link)
                .font(.callout)
        }
        .padding(.horizontal, 4)
        .padding(.top, 10)
        .overlay(alignment: .bottom) { ErrorText(message: history.errorMessage) }
    }

    private func card(_ transcript: Transcript) -> some View {
        let isHovered = window.hovered == transcript.id
        let isAppending = window.appendingTo == transcript.id
        let text = window.shownText(of: transcript)
        return VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.system(size: 15, design: .serif))
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Text(transcript.createdAt.formatted(date: .omitted, time: .shortened)
                    + " · " + Self.words(UsageStore.words(in: text)) + (originalState(of: transcript).map { " · \($0)" } ?? ""))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if isAppending {
                    Label(window.state == .recording ? "Listening…" : "Adding…", systemImage: "mic.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    // Always there for the keyboard and VoiceOver, only seen under the pointer.
                    HStack(spacing: 6) {
                        Button("Add More", systemImage: "mic.badge.plus") { window.addMore(to: transcript) }
                            .disabled(window.isBusy)
                            .help("Dictate more and add it to the end of this transcript")
                        if transcript.original != nil { originalButton(transcript) }
                        let isCopied = model.copiedID == transcript.id
                        Button(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc") {
                            model.copy(transcript, text)
                        }
                    }
                    .controlSize(.small)
                    .opacity(isHovered || model.copiedID == transcript.id ? 1 : 0)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .cardBackground(highlighted: isAppending)
        .onHover { inside in
            if inside { window.hovered = transcript.id } else if window.hovered == transcript.id { window.hovered = nil }
        }
        .contextMenu {
            Button("Copy") { model.copy(transcript, text) }
            if transcript.original != nil { originalButton(transcript) }
            Button("Add More") { window.addMore(to: transcript) }.disabled(window.isBusy)
        }
    }

    /// Nil for a transcript that was not corrected.
    private func originalState(of transcript: Transcript) -> String? {
        guard transcript.original != nil else { return nil }
        return window.showingOriginal.contains(transcript.id) ? "Original" : "Corrected"
    }

    private func originalButton(_ transcript: Transcript) -> some View {
        Button(window.showingOriginal.contains(transcript.id) ? "Show Corrected" : "Show Original", systemImage: "arrow.uturn.backward") {
            window.toggleOriginal(of: transcript)
        }
    }

    private func card(_ recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Could not be transcribed", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            HStack {
                Text(recording.createdAt.formatted(date: .omitted, time: .shortened))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Discard…", role: .destructive) { model.discard(recording) }
                Button("Retry", systemImage: "arrow.clockwise") { model.retry(recording) }
            }
            .controlSize(.small)
        }
        .padding(14)
        .cardBackground(highlighted: false)
    }

    private static func words(_ count: Int) -> String { count == 1 ? "1 word" : "\(count.formatted()) words" }
}

/// This week's words, time saved and time speaking, with a small chart. Opens the statistics panel.
struct StatisticsCard: View {
    let report: UsageReport
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Less and less, as the window gets narrower.
            ViewThatFits(in: .horizontal) {
                row(showsBars: true, showsLink: true)
                row(showsBars: true, showsLink: false)
                row(showsBars: false, showsLink: false)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .cardBackground(highlighted: false)
        .accessibilityLabel("This week: \(report.words.formatted()) words, \(UsageReport.duration(report.secondsSaved)) "
            + "saved, \(UsageReport.duration(report.seconds)) speaking")
        .accessibilityHint("Shows the statistics")
    }

    private func row(showsBars: Bool, showsLink: Bool) -> some View {
        HStack(alignment: .center, spacing: 28) {
            figure(report.words.formatted() + " words", "this week", isMain: true)
            figure(UsageReport.duration(report.secondsSaved), "saved")
            figure(UsageReport.duration(report.seconds), "speaking")
            Spacer(minLength: 8)
            if showsBars { WeekBars(bars: report.bars) }
            if showsLink {
                HStack(spacing: 2) {
                    Text("Statistics")
                    Image(systemName: "chevron.right").imageScale(.small)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize()
            }
        }
    }

    private func figure(_ value: String, _ label: String, isMain: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(isMain ? .system(size: 22, weight: .bold) : .system(size: 15, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .fixedSize()
    }
}

/// Words per day, today in honey.
private struct WeekBars: View {
    let bars: [UsageReport.Bar]

    var body: some View {
        let most = max(1, bars.map(\.words).max() ?? 0)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(bars) { bar in
                RoundedRectangle(cornerRadius: 2)
                    .fill(bar.id == bars.last?.id ? AnyShapeStyle(Color.honey) : AnyShapeStyle(.quaternary))
                    .frame(width: 9, height: max(3, 34 * Double(bar.words) / Double(most)))
            }
        }
        .frame(height: 34, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// The record button at the bottom of the window, or what the dictation is doing.
struct RecordDock: View {
    let window: WindowModel
    let shortcut: GlobalShortcut

    var body: some View {
        ZStack {
            if window.isBusy {
                DictationBar(window: window)
            } else {
                HStack {
                    Text("Click to dictate here").foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 6) {
                        Text("Anywhere else:").foregroundStyle(.secondary)
                        Text(shortcut.current.textInSentence)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: .rect(cornerRadius: 5))
                    }
                }
                .font(.callout)
                .padding(.horizontal, 32)
                RecordButton(symbol: "mic.fill", label: "Dictate", action: window.record)
                    .help("Dictate here. The text appears at the top.")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
        .padding(.bottom, 22)
        .background(alignment: .top) {
            // The cards fade out under the button.
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor).opacity(0), Color(nsColor: .windowBackgroundColor)],
                startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35)
            )
            .padding(.top, -30)
        }
    }
}

/// The honey circle with a microphone, or a stop square while recording.
private struct RecordButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.ink)
                .frame(width: 60, height: 60)
                .background(Color.honey, in: .circle)
                .shadow(color: Color.honey.opacity(0.45), radius: 9, y: 4)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// While dictating: what is happening, for how long, how loud, and how to stop.
private struct DictationBar: View {
    let window: WindowModel

    var body: some View {
        HStack(spacing: 16) {
            switch window.state {
            case .recording:
                Circle().fill(.red).frame(width: 9, height: 9).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.medium)
                    if let startedAt = window.startedAt {
                        Text(startedAt, style: .timer).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                LevelLine(level: window.level).frame(width: 150, height: 26)
                Button("Cancel") { window.cancel() }
                RecordButton(symbol: "stop.fill", label: "Stop", action: window.stop)
                    .scaleEffect(0.8)
                    .frame(width: 48, height: 48)
            case .transcribing:
                ProgressView().controlSize(.small)
                Text("Transcribing…").font(.callout).fontWeight(.medium)
                Button("Cancel") { window.cancel() }
            case .correcting:
                ProgressView().controlSize(.small)
                Text("Correcting…").font(.callout).fontWeight(.medium)
                Button("Use Original") { window.useOriginal() }
            case .askingPermission:
                ProgressView().controlSize(.small)
                Text("Waiting for microphone permission…").font(.callout)
            case .idle:
                EmptyView()
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, window.state == .recording ? 6 : 20)
        .frame(minHeight: 60)
        .background(.regularMaterial, in: .capsule)
        .overlay { SwiftUI.Capsule().strokeBorder(.separator, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private var title: String {
        switch window.destination {
        case .window: "Listening"
        case .appending: "Adding more"
        case .cursor: "Listening for your cursor"
        }
    }
}

/// How loud the microphone is, as a line of bars that move.
private struct LevelLine: View {
    let level: @MainActor () -> Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { context in
            let heights = Self.heights(at: context.date.timeIntervalSinceReferenceDate, level: level())
            HStack(alignment: .center, spacing: 3) {
                ForEach(heights.indices, id: \.self) { index in
                    SwiftUI.Capsule().fill(Color.honey).frame(width: 3, height: heights[index])
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }

    /// A wave that moves along, as high as the voice is loud.
    private static func heights(at time: Double, level: Double) -> [Double] {
        let loudness = min(1, max(0.08, level * 2.2))
        return (0..<18).map { index in
            let wave: Double = 0.55 + 0.45 * sin(time * 7 + Double(index) * 0.7)
            return max(3, 26 * loudness * wave)
        }
    }
}

extension View {
    /// A white card in light mode, a raised one in dark mode, as in Apple's own apps.
    func cardBackground(highlighted: Bool) -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(highlighted ? AnyShapeStyle(Color.honey) : AnyShapeStyle(.separator),
                                  lineWidth: highlighted ? 2 : 0.5)
            }
    }
}
