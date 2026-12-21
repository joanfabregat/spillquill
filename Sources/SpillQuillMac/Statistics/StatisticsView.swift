import Charts
import Observation
import SwiftUI
import SpillQuillCore

@MainActor
@Observable
final class StatisticsModel {
    var period = UsagePeriod.week { didSet { selected = nil } }
    /// The bar under the pointer.
    var selected: Int?
    var asksToReset = false
    private(set) var errorMessage: String?
    private let usage: UsageStore

    init(usage: UsageStore) {
        self.usage = usage
    }

    var isEmpty: Bool { usage.entries.isEmpty }
    var entries: [Usage] { usage.entries }
    var report: UsageReport { UsageReport(usage.entries, period: period) }

    func reset() {
        do {
            try usage.clear()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct StatisticsView: View {
    @Bindable var model: StatisticsModel
    /// In the side panel of the window: one column.
    var isCompact = false

    var body: some View {
        if model.isEmpty {
            ContentUnavailableView(
                "No statistics yet", systemImage: "chart.bar",
                description: Text("SpillQuill counts your words from the next dictation on.")
            )
        } else {
            ScrollView { content(model.report).padding(isCompact ? 16 : 20) }
        }
    }

    private func content(_ report: UsageReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Period", selection: $model.period) {
                ForEach(UsagePeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.bottom, 4)

            // All as high as the highest one.
            let tiles = isCompact ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            tiles {
                StatisticsTile(title: "Words dictated", value: report.words.formatted(), note: report.comparison)
                StatisticsTile(
                    title: "Time speaking", value: UsageReport.duration(report.seconds),
                    note: report.wordsPerMinute.map { "about \($0) words a minute" } ?? ""
                )
                StatisticsTile(
                    title: "Time saved", value: UsageReport.duration(report.secondsSaved),
                    note: "compared with typing at \(Int(UsageReport.typedWordsPerMinute)) words a minute"
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            WordsChart(report: report, selected: $model.selected, height: isCompact ? 140 : 190).statisticsCard()
            if !report.services.isEmpty { ServicesTable(report: report).statisticsCard() }

            HStack(alignment: .firstTextBaseline) {
                NoteText("Costs are estimates from public prices. Only these numbers are kept on your Mac, never what "
                    + "you said.")
                Spacer()
                Button("Reset…", role: .destructive) { model.asksToReset = true }
            }
            .padding(.top, 4)
            ErrorText(message: model.errorMessage)
        }
        .confirmationDialog("Reset the statistics?", isPresented: $model.asksToReset) {
            Button("Reset Statistics", role: .destructive, action: model.reset)
        } message: {
            Text("All counts will be deleted and start again from zero. This cannot be undone.")
        }
    }
}

private struct StatisticsTile: View {
    let title: String
    let value: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 26, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            NoteText(note)
            Spacer(minLength: 0)
        }
        .statisticsCard()
        .accessibilityElement(children: .combine)
    }
}

private struct WordsChart: View {
    let report: UsageReport
    @Binding var selected: Int?
    var height: Double = 190

    /// With few bars, each has its number above it.
    private var showsNumbers: Bool { report.bars.count <= 12 }

    private var caption: String {
        if let bar = report.bars.first(where: { $0.id == selected }) { return "\(bar.name): \(Self.words(bar.words))" }
        guard !showsNumbers, let best = report.best else { return "" }
        return "Most: \(best.name), \(Self.words(best.words))"
    }

    private static func words(_ count: Int) -> String { count == 1 ? "1 word" : "\(count.formatted()) words" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(report.chartTitle).fontWeight(.medium)
                Spacer()
                Text(caption).foregroundStyle(.secondary)
            }
            chart.frame(height: height)
        }
    }

    private var chart: some View {
        Chart(report.bars) { bar in
            BarMark(
                x: .value("Time", "\(bar.id)"), y: .value("Words", bar.words),
                width: showsNumbers ? .ratio(0.6) : .ratio(0.72)
            )
            .foregroundStyle(Color.accentColor.opacity(selected == nil || selected == bar.id ? 1 : 0.5))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
            .annotation(position: .top, spacing: 3) {
                if showsNumbers {
                    Text(bar.words.formatted()).font(.caption).foregroundStyle(bar.words == 0 ? .tertiary : .primary)
                }
            }
            .accessibilityLabel(bar.name)
            .accessibilityValue(Self.words(bar.words))
        }
        .chartXScale(domain: report.bars.map { "\($0.id)" })
        .chartXAxis {
            AxisMarks(preset: .aligned, values: report.bars.filter { !$0.label.isEmpty }.map { "\($0.id)" }) { value in
                AxisValueLabel(centered: true, collisionResolution: .disabled) {
                    let bar = report.bars.first { "\($0.id)" == value.as(String.self) }
                    Text(bar?.label ?? "").font(.caption).fixedSize()
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                // Faint, because they can run through a number.
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel { Text((value.as(Int.self) ?? 0).formatted()).font(.caption) }
            }
        }
        .chartYScale(domain: .automatic(includesZero: true))
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                    guard case .active(let point) = phase, let plot = proxy.plotFrame else {
                        selected = nil
                        return
                    }
                    let id: String? = proxy.value(atX: point.x - geometry[plot].minX)
                    selected = id.flatMap(Int.init)
                }
            }
        }
    }
}

private struct ServicesTable: View {
    let report: UsageReport

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
            GridRow {
                Text("Services").fontWeight(.medium)
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                Text("Time").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                Text("Cost").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            }
            ForEach(report.services) { service in
                GridRow {
                    Text(service.vendor.name)
                    ShareBar(share: report.seconds > 0 ? service.seconds / report.seconds : 0)
                    Text(UsageReport.duration(service.seconds)).monospacedDigit()
                    Text(UsageReport.price(service.cost)).monospacedDigit()
                }
            }
            Divider()
            GridRow {
                Text("Total")
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                Text(UsageReport.duration(report.seconds)).monospacedDigit()
                Text(UsageReport.price(report.cost)).monospacedDigit()
            }
            .fontWeight(.medium)
        }
    }
}

private struct ShareBar: View {
    let share: Double

    var body: some View {
        GeometryReader { geometry in
            SwiftUI.Capsule().fill(.quaternary)
            SwiftUI.Capsule().fill(Color.accentColor).frame(width: max(8, geometry.size.width * share))
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

private extension View {
    func statisticsCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5) }
    }
}
