import AppKit
import SwiftUI
import SpillQuillCore

/// The parts of the menu that are not plain items. Their width sets the menu's width, and they line up with the
/// plain items: the check mark column, the titles, and the right edge where the times and percentages end.
///
/// The insets were measured on macOS 26. A menu puts the titles of its items 34 points from its left edge. On the
/// right it keeps 47 points for shortcuts when an item shows one, and 31 for the arrow of a submenu, so the menu shows
/// no shortcuts: they are written as gray text instead, and the keys are on hidden items. A tab stop further right
/// than `trailingTab` would make the menu wider than these panels.
@MainActor
enum MenuPanels {
    static let width = 360.0
    /// Where the icons start, in the check mark column, and where the titles start.
    static let markInset = 12.0
    static let textInset = 34.0
    /// From the right edge of the menu to where the panels, times and percentages end, as the separators do.
    static let trailingInset = 17.0
    /// Where the right-aligned times and percentages end, measured from the start of the titles. A submenu's
    /// arrow takes 31 points on the right, so with one they end before it.
    static func trailingTab(withSubmenus: Bool = false) -> Double {
        width - textInset - (withSubmenus ? 31 : trailingInset)
    }

    /// `title` is not shown, but names the item for VoiceOver and tests.
    static func item<Content: View>(_ content: Content, title: String = "") -> NSMenuItem {
        let view = NSHostingView(rootView: content.frame(width: width, alignment: .leading))
        view.frame.size = view.fittingSize
        let item = NSMenuItem()
        item.title = title
        item.view = view
        return item
    }

    /// A section's title with its colored icon in the check mark column.
    static func section(_ title: String, symbol: String, color: Color) -> NSMenuItem {
        let header = HStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 15, height: 15)
                .background(color.gradient, in: .rect(cornerRadius: 4))
                .frame(width: textInset - markInset, alignment: .leading)
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        }
        .padding(.leading, markInset)
        .padding(.top, 6)
        .padding(.bottom, 3)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        return item(header, title: title)
    }

    /// A symbol for the check mark column of a plain item.
    static func mark(_ symbol: String) -> NSImage? {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular))
    }
}

/// A new version, at the top of the menu in a purple-tinted row. Only in the edition from GitHub.
struct UpdateBanner: View {
    let title: String
    let detail: String
    let isEnabled: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.white, .purple)
                    .frame(width: MenuPanels.textInset - MenuPanels.markInset - 4, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .padding(.leading, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .background(.purple.opacity(0.14), in: .rect(cornerRadius: 8))
        .padding(.leading, MenuPanels.markInset - 4)
        .padding(.trailing, MenuPanels.trailingInset - 4)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The app's icon and name, what it is doing, and how to dictate.
struct MenuHeader: View {
    enum Badge {
        case ready, recording, transcribing, waiting, problem
        /// Ready, with Parakeet standing in for the chosen vendor.
        case offline

        var text: String {
            switch self {
            case .ready: "Ready"
            case .recording: "Recording"
            case .transcribing: "Transcribing"
            case .waiting: "Waiting"
            case .problem: "Needs attention"
            case .offline: "Offline"
            }
        }

        var color: Color {
            switch self {
            case .ready: .green
            case .recording: .red
            case .transcribing: .orange
            case .waiting: .gray
            case .problem, .offline: .orange
            }
        }
    }

    let badge: Badge
    let hint: String

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("SpillQuill").font(.headline)
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(badge.text)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(badge.color.opacity(0.3), in: .capsule)
        }
        .padding(.leading, MenuPanels.markInset)
        .padding(.trailing, MenuPanels.trailingInset)
        .padding(.vertical, 8)
    }
}

/// Today's words, with the last seven days for comparison, then speaking time and time saved, as on the Statistics
/// page.
struct TodayCard: View {
    let words: Int
    /// The last seven days, today last.
    let week: [UsageReport.Bar]
    let speaking: String
    let saved: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(words.formatted()).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                Text("words today").font(.callout).foregroundStyle(.secondary)
            }
            WeekBars(week: week).padding(.top, 10)
            HStack(spacing: 16) {
                figure(speaking, "speaking", symbol: "mic.fill", color: .green)
                // "saved" alone reads as audio that was kept.
                figure(saved, "faster than typing", symbol: "bolt.fill", color: .orange)
                    .help("Compared with typing at \(Int(UsageReport.typedWordsPerMinute)) words a minute")
            }
            .padding(.top, 12)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .padding(.leading, MenuPanels.markInset)
        .padding(.trailing, MenuPanels.trailingInset)
        .padding(.vertical, 6)
    }

    private func figure(_ value: String, _ label: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            Text(value).fontWeight(.semibold).monospacedDigit()
            Text(label).foregroundStyle(.secondary)
        }
        .font(.callout)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Words per day, today highlighted.
private struct WeekBars: View {
    let week: [UsageReport.Bar]

    var body: some View {
        let most = max(1, week.map(\.words).max() ?? 0)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(week) { day in
                let isToday = day.id == week.last?.id
                VStack(spacing: 4) {
                    // Days without words still show a sliver, so that the week reads as seven days.
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                        .fill(Color.purple.opacity(isToday ? 1 : 0.4))
                        .frame(height: max(2, 40 * Double(day.words) / Double(most)))
                        .frame(height: 40, alignment: .bottom)
                    Text(day.label)
                        .font(.caption2)
                        .foregroundStyle(isToday ? .primary : .secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity)
                .help("\(day.name): \(day.words.formatted()) words")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(day.name): \(day.words.formatted()) words")
            }
        }
    }
}
