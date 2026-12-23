import SwiftUI
import SpillQuillCore

/// A section of its own, with every row aligned the same way.
struct SyncSettings: View {
    let sync: SettingsSync
    let keySync: KeySync?

    var body: some View {
        Section("iCloud") {
            Toggle(isOn: isOn) {
                IconLabel(
                    "Sync with iCloud", symbol: "icloud.fill", color: .blue,
                    note: "Keeps your personal dictionary, replacements and languages the same on your Macs, iPhone "
                        + "and iPad."
                        + (keySync?.isAvailable == true ? "" : " API keys stay on this Mac.")
                )
            }
            ErrorText(message: Self.message(for: sync.problem))
            if sync.isOn {
                if let keySync, keySync.isAvailable {
                    Toggle(isOn: Binding(get: { keySync.isOn }, set: { $0 ? keySync.turnOn() : keySync.turnOff() })) {
                        IconLabel(
                            "Include API keys", symbol: "key.fill", color: .gray,
                            note: "Through iCloud Keychain, which encrypts them end to end: Apple can’t read them. They "
                                + "reach your devices that have iCloud Keychain on."
                        )
                    }
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        if sync.isSyncing { ProgressView().controlSize(.small) }
                        Button("Sync Now", action: sync.syncNow).disabled(sync.isSyncing || !sync.isAvailable)
                    }
                } label: {
                    IconLabel(
                        "Automatic sync", symbol: "arrow.triangle.2.circlepath", color: .green,
                        note: Self.status(
                            isAvailable: sync.isAvailable, isSyncing: sync.isSyncing, lastSynced: sync.lastSynced
                        ) + "\nOther devices may take a few minutes to catch up."
                    )
                }
            }
        }
    }

    /// "Last synced today at 19:37."
    static func status(
        isAvailable: Bool, isSyncing: Bool, lastSynced: Date?, now: Date = Date(), calendar: Calendar = .current
    ) -> String {
        guard isAvailable else { return "This Mac is not signed in to iCloud." }
        if isSyncing { return "Syncing…" }
        guard let lastSynced else { return "Not synced yet on this Mac." }
        let time = lastSynced.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(lastSynced, inSameDayAs: now) { return "Last synced today at \(time)." }
        return "Last synced on \(lastSynced.formatted(date: .abbreviated, time: .omitted)) at \(time)."
    }

    static func message(for problem: SettingsSync.Problem?) -> String? {
        switch problem {
        case .full: "Your vocabulary and replacements are too large for iCloud. Remove some to sync again."
        case .needsUpdate: "Another Mac has a newer version of SpillQuill. Update this one to sync again."
        case nil: nil
        }
    }

    private var isOn: Binding<Bool> {
        Binding(get: { sync.isOn }, set: {
            $0 ? sync.turnOn() : sync.turnOff()
            keySync?.settingsSyncChanged()
        })
    }
}
