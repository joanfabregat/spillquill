import AVFoundation
import Foundation
import Observation

/// How much was dictated with one vendor, in one hour of today or on one earlier day. Never any text.
public struct Usage: Codable, Equatable, Sendable {
    /// The date where the user was at that time, such as "2026-12-16". Traveling does not move it.
    public let day: String
    /// Nil for earlier days, where only the total is kept.
    public fileprivate(set) var hour: Int?
    public let vendor: Vendor
    public fileprivate(set) var words: Int
    public fileprivate(set) var seconds: Double

    public init(day: String, hour: Int?, vendor: Vendor, words: Int, seconds: Double) {
        self.day = day
        self.hour = hour
        self.vendor = vendor
        self.words = words
        self.seconds = seconds
    }

    /// Always the same calendar, whatever the user's own is, so that the dates can be compared.
    public static func day(of date: Date, in timeZone: TimeZone = .current) -> String {
        let parts = calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func calendar(_ timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// Counts words and time since the first dictation, for the statistics.
@MainActor
@Observable
public final class UsageStore {
    public private(set) var entries: [Usage] = []

    private let directory: URL
    private var file: URL { directory.appending(path: "usage.json") }

    /// A missing or damaged file means that counting starts again.
    public init(directory: URL) {
        self.directory = directory
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Usage].self, from: data) {
            entries = saved
        }
    }

    public func add(
        words: Int, seconds: Double, vendor: Vendor, at date: Date = Date(), in timeZone: TimeZone = .current
    ) throws {
        let today = Usage.day(of: date, in: timeZone)
        let hour = Usage.calendar(timeZone).component(.hour, from: date)
        var merged: [Usage] = []
        for var entry in entries + [Usage(day: today, hour: hour, vendor: vendor, words: words, seconds: seconds)] {
            if entry.day != today { entry.hour = nil }
            let same = merged.firstIndex { $0.day == entry.day && $0.hour == entry.hour && $0.vendor == entry.vendor }
            if let same {
                merged[same].words += entry.words
                merged[same].seconds += entry.seconds
            } else {
                merged.append(entry)
            }
        }
        entries = merged
        try PrivateFiles.createDirectory(directory)
        try PrivateFiles.replace(file, with: JSONEncoder().encode(entries))
    }

    public func clear() throws {
        try PrivateFiles.delete(file)
        entries = []
    }

    /// Also works for languages without spaces between words.
    static func words(in text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in
            count += 1
        }
        return count
    }

    /// Zero for a file that cannot be read.
    static func seconds(ofAudioAt url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url), file.fileFormat.sampleRate > 0 else { return 0 }
        return Double(file.length) / file.fileFormat.sampleRate
    }
}
