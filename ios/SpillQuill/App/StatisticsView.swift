import Charts
import SwiftUI

/// This week's words on the home screen, which opens the statistics. Hidden until the first dictation.
struct WeekStrip: View {
    let usage: UsageStore

    var body: some View {
        if !usage.entries.isEmpty {
            let report = UsageReport(usage.entries, period: .week)
            NavigationLink(value: Route.statistics) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(report.words.formatted()) words").font(.title3.weight(.bold)).foregroundStyle(Ink.text)
                        Text("this week, \(UsageReport.duration(report.secondsSaved)) saved")
                            .font(.footnote).foregroundStyle(Ink.secondary)
                    }
                    Spacer()
                    Sparkline(bars: report.bars)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Ink.card, in: .rect(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .accessibilityLabel("\(report.words) words this week. Statistics")
        }
    }
}

/// One small bar a day, today in honey.
struct Sparkline: View {
    let bars: [UsageReport.Bar]

    var body: some View {
        let most = max(1, bars.map(\.words).max() ?? 1)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(bars) { bar in
                RoundedRectangle(cornerRadius: 2)
                    .fill(bar.id == bars.last?.id ? Ink.honey : Ink.rest)
                    .frame(width: 6, height: max(4, 30 * CGFloat(bar.words) / CGFloat(most)))
            }
        }
        .frame(height: 30, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// The same numbers as the Mac's Statistics pane, stacked for a phone, or in the iPad's side panel.
struct StatisticsView: View {
    let model: AppModel
    var inPanel = false
    @State private var period = UsagePeriod.week

    var body: some View {
        if inPanel {
            content.background(Ink.panel)
        } else {
            content
                .background(Ink.background)
                .navigationTitle("Statistics")
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var content: some View {
        let report = UsageReport(model.services.usage.entries, period: period)
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if inPanel {
                    Text("Statistics").font(.title3.weight(.bold)).foregroundStyle(Ink.text).padding(.top, 4)
                }
                Picker("Period", selection: $period) {
                    ForEach(UsagePeriod.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.bottom, 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.words.formatted()).font(.system(size: 44, weight: .bold)).foregroundStyle(Ink.text)
                    Text("words dictated, \(report.comparison)").font(.subheadline).foregroundStyle(Ink.secondary)
                }
                .padding(.horizontal, 4)
                HStack(spacing: 10) {
                    tile("Time speaking", UsageReport.duration(report.seconds),
                         report.wordsPerMinute.map { "about \($0) words a minute" } ?? "")
                    tile("Time saved", UsageReport.duration(report.secondsSaved),
                         "compared with typing at \(Int(UsageReport.typedWordsPerMinute)) words a minute")
                }
                .fixedSize(horizontal: false, vertical: true)
                chart(report)
                if !report.services.isEmpty { services(report) }
                Text("Costs are estimates from public prices. Only these numbers are kept on your \(Ink.device), never what you said.")
                    .font(.footnote).foregroundStyle(Ink.secondary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16).padding(.bottom, 24).padding(.top, inPanel ? 14 : 0)
        }
    }

    private func tile(_ title: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Ink.secondary)
            Text(value).font(.title2.weight(.bold)).foregroundStyle(Ink.text)
            Text(note).font(.caption).foregroundStyle(Ink.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Ink.card, in: .rect(cornerRadius: 16))
    }

    private func chart(_ report: UsageReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(report.chartTitle).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.text)
            Chart(report.bars) { bar in
                BarMark(x: .value("When", String(bar.id)), y: .value("Words", bar.words))
                    .foregroundStyle(bar.id == report.bars.last?.id && period != .allTime ? Ink.honey : Ink.rest)
                    .cornerRadius(4)
                    .accessibilityLabel(bar.name)
                    .accessibilityValue("\(bar.words) words")
            }
            .chartXAxis {
                AxisMarks { value in
                    let label = value.as(String.self).flatMap { id in report.bars.first { String($0.id) == id }?.label } ?? ""
                    AxisValueLabel { Text(label).font(.caption2).foregroundStyle(Ink.secondary) }
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(Ink.line)
                    AxisValueLabel().foregroundStyle(Ink.secondary)
                }
            }
            .frame(height: 160)
        }
        .padding(14)
        .background(Ink.card, in: .rect(cornerRadius: 16))
    }

    private func services(_ report: UsageReport) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Services").fontWeight(.semibold)
                Spacer()
                Text("Time, cost").foregroundStyle(Ink.secondary)
            }
            .padding(.vertical, 10)
            ForEach(report.services) { service in
                Ink.line.frame(height: 1)
                HStack {
                    Text(service.vendor.name)
                    Spacer()
                    Text("\(UsageReport.duration(service.seconds)), \(UsageReport.price(service.cost))")
                        .foregroundStyle(Ink.secondary)
                }
                .padding(.vertical, 10)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Ink.text)
        .padding(.horizontal, 14).padding(.vertical, 2)
        .background(Ink.card, in: .rect(cornerRadius: 16))
    }
}
