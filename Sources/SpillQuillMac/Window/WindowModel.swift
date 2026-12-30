import Observation
import SwiftUI
import SpillQuillCore

/// What the main window shows besides the transcripts: the statistics panel and the dictation.
@MainActor
@Observable
final class WindowModel {
    var showsStatistics = false {
        didSet { if showsStatistics != oldValue { onStatisticsToggled?(showsStatistics) } }
    }
    /// So that the window can grow to make room for the panel, instead of squeezing the transcripts.
    @ObservationIgnored var onStatisticsToggled: (@MainActor (Bool) -> Void)?
    /// The card under the pointer, which shows its buttons.
    var hovered: UUID?
    /// The corrected transcripts that show their original instead.
    private(set) var showingOriginal: Set<UUID> = []

    private(set) var state = DictationController.State.idle
    private(set) var destination = DictationController.Destination.cursor
    private(set) var startedAt: Date?

    @ObservationIgnored private let toggle: @MainActor (DictationController.Destination) -> Void
    @ObservationIgnored private let cancelRecording: @MainActor () -> Void
    @ObservationIgnored private let cancelTranscribing: @MainActor () -> Void
    @ObservationIgnored let useOriginal: @MainActor () -> Void
    @ObservationIgnored let level: @MainActor () -> Double
    @ObservationIgnored let openSettings: @MainActor () -> Void

    init(
        toggle: @escaping @MainActor (DictationController.Destination) -> Void,
        cancelRecording: @escaping @MainActor () -> Void,
        cancelTranscribing: @escaping @MainActor () -> Void,
        useOriginal: @escaping @MainActor () -> Void = {},
        level: @escaping @MainActor () -> Double,
        openSettings: @escaping @MainActor () -> Void
    ) {
        self.toggle = toggle
        self.cancelRecording = cancelRecording
        self.cancelTranscribing = cancelTranscribing
        self.useOriginal = useOriginal
        self.level = level
        self.openSettings = openSettings
    }

    /// From the dictation controller, whenever it changes.
    func update(state: DictationController.State, destination: DictationController.Destination, startedAt: Date?) {
        if self.state != state { self.state = state }
        if self.destination != destination { self.destination = destination }
        if self.startedAt != startedAt { self.startedAt = startedAt }
    }

    var isBusy: Bool { state != .idle }

    func toggleOriginal(of transcript: Transcript) { showingOriginal.formSymmetricDifference([transcript.id]) }

    /// The version of the text that its card shows, which is also the one to copy.
    func shownText(of transcript: Transcript) -> String {
        showingOriginal.contains(transcript.id) ? transcript.original ?? transcript.text : transcript.text
    }

    /// The transcript that the current dictation adds to, if any.
    var appendingTo: UUID? {
        if case .appending(let id) = destination, isBusy { id } else { nil }
    }

    func record() { toggle(.window) }

    func addMore(to transcript: Transcript) { toggle(.appending(transcript.id)) }

    /// The stop button: the same as pressing the shortcut again.
    func stop() { toggle(.window) }

    func cancel() {
        switch state {
        case .recording, .askingPermission: cancelRecording()
        case .transcribing: cancelTranscribing()
        case .correcting: useOriginal()
        case .idle: break
        }
    }

    /// Entries grouped by day, newest first, with the name of each day.
    static func days(_ entries: [TranscriptEntry], now: Date = Date(), calendar: Calendar = .current)
        -> [(title: String, entries: [TranscriptEntry])] {
        var days: [(title: String, entries: [TranscriptEntry])] = []
        var current: Date?
        for entry in entries {
            let day = calendar.startOfDay(for: entry.createdAt)
            if day != current {
                current = day
                days.append((dayTitle(day, now: now, calendar: calendar), []))
            }
            days[days.count - 1].entries.append(entry)
        }
        return days
    }

    static func dayTitle(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let sameYear = calendar.isDate(day, equalTo: now, toGranularity: .year)
        return sameYear
            ? day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : day.formatted(.dateTime.day().month(.wide).year())
    }
}

extension Color {
    /// SpillQuill's own colour, as on the iPhone: the record button and today's bar.
    static let honey = Color(red: 1, green: 200 / 255, blue: 61 / 255)
    /// Dark enough to read on honey.
    static let ink = Color(red: 22 / 255, green: 36 / 255, blue: 63 / 255)
}
