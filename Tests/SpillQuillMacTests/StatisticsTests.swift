import Foundation
import Testing
import SpillQuillCore
@testable import SpillQuillMac

struct StatisticsTests {
    private static let zone = TimeZone(identifier: "America/Los_Angeles")!
    /// Wednesday, December 16, 2026, 14:30 in California.
    private static let now = Date(timeIntervalSince1970: 1_797_460_200)

    private static let entries = [
        Usage(day: "2025-11-02", hour: nil, vendor: .openAI, words: 1000, seconds: 600),
        Usage(day: "2026-11-17", hour: nil, vendor: .openAI, words: 300, seconds: 120),
        Usage(day: "2026-12-10", hour: nil, vendor: .google, words: 200, seconds: 60),
        Usage(day: "2026-12-16", hour: 9, vendor: .microsoft, words: 150, seconds: 60),
        Usage(day: "2026-12-16", hour: 20, vendor: .parakeet, words: 50, seconds: 30),
    ]

    private func report(_ period: UsagePeriod, _ entries: [Usage] = entries) -> UsageReport {
        UsageReport(entries, period: period, now: Self.now, timeZone: Self.zone, locale: Locale(identifier: "en_US"))
    }

    @Test func todayGoesByHour() {
        let today = report(.today)
        #expect(today.words == 200)
        #expect(today.bars.map(\.id) == Array(8...20))
        #expect(today.bars[1].words == 150)
        #expect(today.bars.last?.words == 50)
        #expect(today.services.map(\.vendor) == [.microsoft, .parakeet])
        #expect(today.wordsPerMinute == 133)
        // 5 minutes of typing instead of 90 seconds of speaking.
        #expect(today.secondsSaved == 210)
    }

    @Test func weekAndMonthEndToday() {
        let week = report(.week)
        #expect(week.bars.map(\.label) == ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Today"])
        #expect(week.bars.map(\.words) == [200, 0, 0, 0, 0, 0, 200])
        let month = report(.month)
        #expect(month.bars.count == 30)
        #expect(month.bars[0].words == 300)
        #expect(month.words == 700)
        #expect(month.best?.name == "Tue, Nov 17")
    }

    @Test func allTimeCountsEverythingButShowsAYearAtMost() {
        let all = report(.allTime)
        #expect(all.words == 1700)
        #expect(all.bars.count == 12)
        #expect(all.bars.map(\.words).suffix(2) == [300, 400])
        #expect(report(.allTime, [Self.entries[3]]).bars.map(\.label) == ["Jul", "Aug", "Sep", "Oct", "Nov", "Dec"])
    }

    @Test func pricesEachService() {
        let hour = Vendor.allCases.map { Usage(day: "2026-12-16", hour: 9, vendor: $0, words: 1, seconds: 3600) }
        let costs = Dictionary(uniqueKeysWithValues: report(.today, hour).services.map {
            ($0.vendor, UsageReport.price($0.cost))
        })
        #expect(costs == [.openAI: "$0.27", .microsoft: "$0.10", .google: "$0.19", .parakeet: "Free"])
        #expect(UsageReport.price(0.004) == "< $0.01")
    }

    @Test func worksWithoutAnyUse() {
        for period in UsagePeriod.allCases {
            let empty = report(period, [])
            #expect(empty.words == 0)
            #expect(empty.best == nil)
            #expect(empty.wordsPerMinute == nil)
            #expect(!empty.bars.isEmpty)
        }
    }

    @Test func writesDurations() {
        #expect([0, 12, 60, 3599, 3660, 36_000].map(UsageReport.duration) == [
            "0 min", "12 sec", "1 min", "1 h 00", "1 h 01", "10 h 00",
        ])
    }
}
