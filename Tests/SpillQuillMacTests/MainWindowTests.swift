import Foundation
import Testing
import SpillQuillCore
@testable import SpillQuillMac

@MainActor
struct MainWindowTests {
    private func model() -> WindowModel {
        WindowModel(toggle: { _ in }, cancelRecording: {}, cancelTranscribing: {}, level: { 0 }, openSettings: {})
    }

    @Test func groupsTranscriptsByDay() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 17))!
        let entries = [-1, -3, -26, -24 * 5].map {
            TranscriptEntry.transcript(Transcript(text: "\($0)", createdAt: now.addingTimeInterval(Double($0) * 3600)))
        }
        let days = WindowModel.days(entries, now: now, calendar: calendar)
        #expect(days.map(\.title).prefix(2) == ["Today", "Yesterday"])
        #expect(days.map(\.entries.count) == [2, 1, 1])
    }

    @Test func knowsWhichTranscriptGetsMore() {
        let window = model()
        let id = UUID()
        window.update(state: .recording, destination: .appending(id), startedAt: Date())
        #expect(window.appendingTo == id)
        window.update(state: .idle, destination: .cursor, startedAt: nil)
        #expect(window.appendingTo == nil)
        #expect(!window.isBusy)
    }

    @Test func aCardShowsTheOriginalOnRequest() {
        let window = model()
        let transcript = Transcript(text: "On Wednesday.", original: "On Tuesday, no, Wednesday.")
        #expect(window.shownText(of: transcript) == "On Wednesday.")
        window.toggleOriginal(of: transcript)
        #expect(window.shownText(of: transcript) == "On Tuesday, no, Wednesday.")
        window.toggleOriginal(of: transcript)
        #expect(window.shownText(of: transcript) == "On Wednesday.")
    }

    @Test func settingsAreGroupedLikeSystemSettings() {
        // Each page once.
        #expect(SettingsPage.groups.flatMap(\.pages).count == SettingsPage.allCases.count)
        #expect(Set(SettingsPage.groups.flatMap(\.pages)) == Set(SettingsPage.allCases))
        #expect(SettingsPage.groups.map(\.title) == [nil, "Speech", "Privacy & Access"])
    }
}
