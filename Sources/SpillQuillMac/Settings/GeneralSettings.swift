import SwiftUI
import SpillQuillCore

struct GeneralSettings: View {
    let system: SystemStatus
    let sync: SettingsSync?
    let keySync: KeySync?
    let icons: MenuBarIconChoice
    let updates: Updates?

    var body: some View {
        Form {
            Section {
                LaunchAtLogin(system: system)
                LabeledContent {
                    Picker("Menu bar icon", selection: Binding(get: { icons.current }, set: { icons.select($0) })) {
                        ForEach(MenuBarIcon.allCases) { icon in
                            Image(nsImage: icon.image(accessibilityDescription: icon.name)).tag(icon)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                } label: {
                    IconLabel("Menu bar icon", symbol: "paintpalette.fill", color: .pink)
                }
                if let sync { SyncSettings(sync: sync, keySync: keySync) }
            }
            if let updates { UpdateSettings(updates: updates) }
        }
        .formStyle(.grouped)
    }
}
