import SwiftUI

struct UpdateSettings: View {
    let updates: Updates

    var body: some View {
        Section("Updates") {
            Toggle("Check for updates once a day", isOn: checksDaily)
            LabeledContent {
                if let version = updates.available {
                    Button("Update to \(version)…") { updates.install() }.disabled(updates.status == .checking)
                } else {
                    Button("Check for Updates") { updates.checkNow() }.disabled(updates.status == .checking)
                }
            } label: {
                Text("Version \(updates.version)")
                if let note = Self.note(for: updates) { NoteText(note) }
            }
        }
    }

    static func note(for updates: Updates) -> String? {
        switch updates.status {
        case .checking: "Checking…"
        case .failed: "Could not check for updates. Check your internet connection and try again."
        case .idle, .upToDate:
            if let version = updates.available {
                "Version \(version) is available."
            } else if updates.status == .upToDate {
                "SpillQuill is up to date."
            } else {
                nil
            }
        }
    }

    private var checksDaily: Binding<Bool> {
        Binding(get: { updates.checksDaily }, set: { updates.setChecksDaily($0) })
    }
}
