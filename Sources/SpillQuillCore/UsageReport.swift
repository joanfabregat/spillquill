import Foundation

public enum UsagePeriod: CaseIterable, Identifiable {
    case today, week, month, allTime

    public var id: Self { self }

    public var title: String {
        switch self {
        case .today: "Today"
        case .week: "Week"
        case .month: "Month"
        case .allTime: "All Time"
        }
    }
}

/// Everything the statistics show for one period.
public struct UsageReport {
    public struct Bar: Identifiable, Equatable {
        public let id: Int
        /// Below the bar. Empty where there is no room.
        public let label: String
        public let name: String
        public let words: Int
    }

    public struct Service: Identifiable, Equatable {
        public let vendor: Vendor
        public let seconds: Double
        public var cost: Double { seconds / 60 * vendor.dollarsPerMinute }
        public var id: Vendor { vendor }
    }

    public static let typedWordsPerMinute = 40.0
    private static let wordsPerPage = 270.0
    private static let pagesPerBook = 300.0

    public let chartTitle: String
    public let bars: [Bar]
    public let words: Int
    public let seconds: Double
    /// The most used one first.
    public let services: [Service]

    public var cost: Double { services.reduce(0) { $0 + $1.cost } }
    public var wordsPerMinute: Int? { seconds < 1 ? nil : Int((Double(words) / seconds * 60).rounded()) }
    public var secondsSaved: Double { max(0, Double(words) / Self.typedWordsPerMinute * 60 - seconds) }
    /// Nil when nothing was dictated.
    public var best: Bar? { bars.max { $0.words < $1.words }.flatMap { $0.words > 0 ? $0 : nil } }

    public init(
        _ entries: [Usage], period: UsagePeriod, now: Date = Date(), timeZone: TimeZone = .current,
        locale: Locale = .current
    ) {
        let calendar = Usage.calendar(timeZone)
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
        let today = calendar.startOfDay(for: now)
        func key(_ date: Date) -> String { Usage.day(of: date, in: timeZone) }
        func words(_ entries: [Usage]) -> Int { entries.reduce(0) { $0 + $1.words } }

        let included: [Usage]
        switch period {
        case .today:
            included = entries.filter { $0.day == key(now) }
            let used = included.compactMap(\.hour)
            // A working day, or longer if needed.
            let hours = Array(min(8, used.min() ?? 8)...max(17, used.max() ?? 17))
            chartTitle = "Words per hour"
            bars = hours.map { hour in
                let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: today) ?? today
                let name = date.formatted(style.hour())
                // Fewer labels when the day is long.
                let hasLabel = hours.count <= 12 || (hour - hours[0]) % 3 == 0
                return Bar(
                    id: hour, label: hasLabel ? name : "", name: name, words: words(included.filter { $0.hour == hour })
                )
            }
        case .week, .month:
            let count = period == .week ? 7 : 30
            let days = (0..<count).map { calendar.date(byAdding: .day, value: $0 - count + 1, to: today) ?? today }
            let first = key(days[0]), last = key(now)
            // Such dates can be compared as text.
            included = entries.filter { $0.day >= first && $0.day <= last }
            chartTitle = "Words per day"
            bars = days.enumerated().map { index, date in
                let isToday = index == count - 1
                let label = if isToday {
                    "Today"
                } else if period == .week {
                    date.formatted(style.weekday(.abbreviated))
                } else {
                    // Once a week, but not right next to "Today".
                    index % 7 == 1 && index < count - 3 ? date.formatted(style.month(.abbreviated).day()) : ""
                }
                let name = isToday ? "Today" : date.formatted(style.weekday(.abbreviated).month(.abbreviated).day())
                let dayKey = key(date)
                return Bar(id: index, label: label, name: name, words: words(included.filter { $0.day == dayKey }))
            }
        case .allTime:
            included = entries
            let thisMonth = calendar.dateInterval(of: .month, for: now)?.start ?? today
            let months = (0..<12).map { calendar.date(byAdding: .month, value: $0 - 11, to: thisMonth) ?? thisMonth }
            let firstUse = entries.map(\.day).min() ?? key(now)
            // At least half a year, so that a new user does not see a single bar.
            let shown = months.enumerated().filter { $0.offset >= 6 || key($0.element).prefix(7) >= firstUse.prefix(7) }
            chartTitle = "Words per month"
            bars = shown.map { index, date in
                let month = key(date).prefix(7)
                return Bar(
                    id: index, label: date.formatted(style.month(.abbreviated)),
                    name: date.formatted(style.month(.wide).year()),
                    words: words(included.filter { $0.day.prefix(7) == month })
                )
            }
        }
        self.words = words(included)
        seconds = included.reduce(0) { $0 + $1.seconds }
        services = Vendor.allCases.compactMap { vendor in
            let entries = included.filter { $0.vendor == vendor }
            return entries.isEmpty ? nil : Service(vendor: vendor, seconds: entries.reduce(0) { $0 + $1.seconds })
        }
        .sorted { $0.seconds > $1.seconds }
    }

    /// Something to picture the number of words by.
    public var comparison: String {
        let pages = Double(words) / Self.wordsPerPage
        if words == 0 { return "nothing yet" }
        if pages < 1.5 { return pages < 0.75 ? "less than a book page" : "about a book page" }
        if pages < Self.pagesPerBook { return "about \(Int(pages.rounded())) book pages" }
        return "about \((pages / Self.pagesPerBook).formatted(.number.precision(.fractionLength(1)))) books of 300 pages"
    }

    public static func duration(_ seconds: Double) -> String {
        if seconds > 0, seconds < 59.5 { return "\(max(1, Int(seconds.rounded()))) sec" }
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }

    public static func price(_ dollars: Double) -> String {
        if dollars == 0 { return "Free" }
        return dollars < 0.01 ? "< $0.01" : String(format: "$%.2f", dollars)
    }
}
