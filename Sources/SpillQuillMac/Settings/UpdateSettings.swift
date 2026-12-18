import SwiftUI

/// Only in the edition from GitHub: the App Store updates the other one.
struct UpdateSettings: View {
    let updates: Updates

    var body: some View {
        Section("Updates") {
            Toggle(isOn: checksDaily) {
                IconLabel(
                    "Check for updates automatically", symbol: "arrow.triangle.2.circlepath", color: .purple,
                    note: "Once a day. Only asks GitHub for the latest version."
                )
            }
            Toggle(isOn: installsAutomatically) {
                IconLabel(
                    "Install updates automatically", symbol: "arrow.down.circle.fill", color: .purple,
                    note: "Downloads in the background and installs when you quit or restart."
                )
            }
            .disabled(!updates.checksDaily)
            LabeledContent {
                if let version = updates.available {
                    Button(Self.installTitle(for: updates, version: version)) { updates.install() }
                        .disabled(updates.status == .checking)
                } else {
                    Button("Check for Updates") { updates.checkNow() }.disabled(updates.status == .checking)
                }
            } label: {
                IconLabel(
                    "Version \(updates.version)", symbol: "info.circle.fill", color: .gray, note: Self.note(for: updates)
                )
            }
        }
    }

    static func installTitle(for updates: Updates, version: String) -> String {
        updates.isDownloaded ? "Restart to Update" : "Update to \(version)…"
    }

    static func note(for updates: Updates, now: Date = Date(), calendar: Calendar = .current) -> String? {
        switch updates.status {
        case .checking: "Checking…"
        case .failed: "Could not check for updates. Check your internet connection and try again."
        case .idle, .upToDate:
            if let version = updates.available {
                updates.isDownloaded
                    ? "Version \(version) is ready. It installs when SpillQuill quits."
                    : "Version \(version) is available."
            } else if updates.status == .upToDate {
                ["SpillQuill is up to date.", updates.lastChecked.map { checked($0, now: now, calendar: calendar) }]
                    .compactMap { $0 }.joined(separator: " ")
            } else {
                nil
            }
        }
    }

    /// "Checked today at 10:42."
    static func checked(_ date: Date, now: Date, calendar: Calendar) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "Checked today at \(time)." }
        return "Checked on \(date.formatted(date: .abbreviated, time: .omitted))."
    }

    private var checksDaily: Binding<Bool> {
        Binding(get: { updates.checksDaily }, set: { updates.setChecksDaily($0) })
    }

    /// Off whenever the daily check is off, since nothing would find the updates.
    private var installsAutomatically: Binding<Bool> {
        Binding(
            get: { updates.checksDaily && updates.installsAutomatically },
            set: { updates.setInstallsAutomatically($0) }
        )
    }
}
