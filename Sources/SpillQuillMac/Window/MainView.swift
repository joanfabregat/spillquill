import SwiftUI
import SpillQuillCore

/// One panel: this week's numbers, the transcripts, and the record button. The statistics open at the side.
struct MainView: View {
    static let panelWidth: CGFloat = 340

    @Bindable var window: WindowModel
    let transcripts: TranscriptsModel
    let statistics: StatisticsModel
    let history: HistoryForm
    let shortcut: GlobalShortcut

    // Only standard containers and controls, which take on Liquid Glass by themselves where macOS has it.
    var body: some View {
        HStack(spacing: 0) {
            TranscriptsView(
                model: transcripts, window: window, history: history, statistics: statistics, shortcut: shortcut
            )
            .frame(minWidth: 460)
            .background(Color(nsColor: .windowBackgroundColor))
            if window.showsStatistics {
                Divider()
                // At the side, like the inspector of Notes or Finder, so that the transcripts stay in view.
                VStack(alignment: .leading, spacing: 0) {
                    Text("Statistics").font(.headline).padding([.horizontal, .top], 16)
                    StatisticsView(model: statistics, isCompact: true)
                }
                .frame(width: Self.panelWidth)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(.background.secondary)
                .transition(.move(edge: .trailing))
            }
        }
        .navigationTitle("SpillQuill")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Statistics", systemImage: "chart.bar.xaxis") {
                    withAnimation { window.showsStatistics.toggle() }
                }
                .help(window.showsStatistics ? "Hide Statistics" : "Show Statistics")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "gearshape") { window.openSettings() }
                    .help("Settings")
            }
        }
        .frame(minHeight: 480)
    }
}

/// A validation or failure message. Shows nothing when there is none.
struct ErrorText: View {
    let message: String?

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct NoteText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
