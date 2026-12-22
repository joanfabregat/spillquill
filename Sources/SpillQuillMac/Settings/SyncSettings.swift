import SwiftUI
import SpillQuillCore

struct SyncSettings: View {
    let sync: SettingsSync
    let keySync: KeySync?

    var body: some View {
        Toggle(isOn: isOn) {
            IconLabel(
                "Sync with iCloud", symbol: "icloud.fill", color: .blue,
                note: "Keeps your personal dictionary, replacements and languages the same on your Macs, iPhone "
                    + "and iPad. "
                    + (keySync?.isAvailable == true ? "" : "API keys stay on this Mac.")
            )
        }
        ErrorText(message: Self.message(for: sync.problem))
        if sync.isOn {
            if let keySync, keySync.isAvailable {
                Toggle(isOn: Binding(get: { keySync.isOn }, set: { $0 ? keySync.turnOn() : keySync.turnOff() })) {
                    IconLabel(
                        "Include API keys", symbol: "key.fill", color: .gray,
                        note: "Through iCloud Keychain, which encrypts them end to end: Apple can’t read them. They reach "
                            + "your devices that have iCloud Keychain on."
                    )
                }
                .padding(.leading, 28)
            }
            LabeledContent {
                Button("Sync Now", action: sync.syncNow)
            } label: {
                NoteText("SpillQuill syncs by itself. macOS may take a few minutes to send changes to your other Macs.")
            }
        }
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
