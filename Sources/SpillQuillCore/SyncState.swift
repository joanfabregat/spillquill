import Foundation

/// The settings as they are stored in iCloud. Every item says when it last changed, and removed items leave a mark.
/// So two devices that changed different things at the same time can be merged without losing anything, in any order.
struct SyncState: Codable, Equatable {
    static let currentVersion = 1

    var version = currentVersion
    var languages = SyncedList<String>()
    var vocabulary = SyncedList<String>()
    var replacements = SyncedList<Replacement>()
    var leavesOutFillers = SyncedValue(value: true, changed: .longAgo)

    mutating func merge(_ other: SyncState, now: Date) {
        languages.merge(other.languages, now: now)
        vocabulary.merge(other.vocabulary, now: now)
        replacements.merge(other.replacements, now: now)
        let values = [leavesOutFillers, other.leavesOutFillers]
        // For the same time, the one that somebody must have chosen: it is not the default.
        leavesOutFillers = values.max { ($0.changed, $1.value ? 1 : 0) < ($1.changed, $0.value ? 1 : 0) }!
        removeTwins(now: now)
    }

    /// The same replacement typed on two devices, before they were synced, has two ids.
    private mutating func removeTwins(now: Date) {
        var seen = Set<[String]>()
        // In an order that is the same everywhere, or each device could remove the other one.
        for (key, entry) in replacements.entries.sorted(by: { $0.key < $1.key }) {
            guard let value = entry.value, !seen.insert([value.heard, value.wanted]).inserted else { continue }
            replacements.remove(key, now: now)
        }
    }
}

struct SyncedValue: Codable, Equatable {
    var value: Bool
    var changed: Date
}

struct SyncedList<Value: Codable & Equatable>: Codable, Equatable {
    struct Entry: Codable, Equatable {
        /// Nil once it is removed.
        var value: Value?
        var changed: Date
        /// Items are sorted by this. A new one gets the time, and one between two others gets a number between theirs.
        var position: Double
    }

    /// How long a device can be offline before what was removed elsewhere comes back.
    static var remembersRemovalsFor: TimeInterval { 365 * 24 * 60 * 60 }

    var entries: [String: Entry] = [:]

    var items: [Value] {
        entries.filter { $0.value.value != nil }
            .sorted { ($0.value.position, $0.key) < ($1.value.position, $1.key) }
            .compactMap(\.value.value)
    }

    /// Notes what changed since the last time. `isKnown` says whether this version of the app can show an item at
    /// all. If not, it is not missing because the user removed it.
    mutating func record(_ items: [(key: String, value: Value)], now: Date, isKnown: (Value) -> Bool) {
        let keys = Set(items.map(\.key))
        for (key, entry) in entries where !keys.contains(key) {
            if let value = entry.value, isKnown(value) { remove(key, now: now) }
        }
        func position(of key: String) -> Double? { entries[key].flatMap { $0.value == nil ? nil : $0.position } }
        var previous: Double?
        for (index, item) in items.enumerated() {
            if let old = position(of: item.key) {
                previous = old
                if entries[item.key]?.value != item.value {
                    entries[item.key] = Entry(value: item.value, changed: after(item.key, now), position: old)
                }
                continue
            }
            let next = items[(index + 1)...].first { position(of: $0.key) != nil }.flatMap { position(of: $0.key) }
            let new = switch (previous, next) {
            case (let previous?, let next?): (previous + next) / 2
            case (nil, let next?): next - 1
            case (let previous?, nil): max(previous + 0.001, now.timeIntervalSinceReferenceDate)
            case (nil, nil): now.timeIntervalSinceReferenceDate
            }
            entries[item.key] = Entry(value: item.value, changed: after(item.key, now), position: new)
            previous = new
        }
    }

    mutating func remove(_ key: String, now: Date) {
        guard let entry = entries[key] else { return }
        entries[key] = Entry(value: nil, changed: after(key, now), position: entry.position)
    }

    mutating func merge(_ other: Self, now: Date) {
        entries.merge(other.entries) { mine, theirs in
            if mine.changed != theirs.changed { return mine.changed > theirs.changed ? mine : theirs }
            // Both devices have to choose the same one. Better to keep something than to lose it.
            func rank(_ entry: Entry) -> String { entry.value.map { "1\($0)" } ?? "0" }
            let (a, b) = (rank(mine), rank(theirs))
            return a == b ? (mine.position <= theirs.position ? mine : theirs) : (a > b ? mine : theirs)
        }
        entries = entries.filter {
            $0.value.value != nil || now.timeIntervalSince($0.value.changed) < Self.remembersRemovalsFor
        }
    }

    /// Later than the last change, even if the clock of the device that made it is ahead.
    private func after(_ key: String, _ now: Date) -> Date {
        guard let last = entries[key]?.changed, last >= now else { return now }
        return last.addingTimeInterval(0.001)
    }
}

extension Date {
    /// For settings that nobody has changed yet.
    static let longAgo = Date(timeIntervalSinceReferenceDate: 0)
}
