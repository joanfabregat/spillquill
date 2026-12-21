import SwiftUI

/// Parakeet's options, unfolded under its row as on the Mac: the download, the filler option, and Remove to get
/// the space back.
struct ParakeetPanel: View {
    @Bindable var parakeet: Parakeet
    let settings: AppSettings
    /// The online engine dictation goes back to once Parakeet is removed.
    let online: Vendor?
    @State private var confirmsRemove = false

    var body: some View {
        Group {
            Text("Your voice never leaves this \(Ink.device). It knows 25 European languages, and makes more mistakes "
                + "than the online engines, above all with names. iOS gives keyboards too little memory for it, so it "
                + "works only for dictation inside SpillQuill.")
                .font(.footnote).foregroundStyle(Ink.secondary)
            status
            Link("Parakeet Ultra by NVIDIA and Moondream, CC BY 4.0",
                 destination: URL(string: "https://huggingface.co/moondream/parakeet-ultra")!)
                .font(.footnote).foregroundStyle(Ink.honey)
        }
        .inkRow()
        .confirmationDialog("Remove Parakeet?", isPresented: $confirmsRemove, titleVisibility: .visible) {
            Button("Remove and turn off Parakeet", role: .destructive) { Task { await parakeet.remove() } }
        } message: {
            Text(removeMessage)
        }
    }

    private var removeMessage: String {
        let after = online.map { "Dictation in the app goes back to \($0.name)." }
            ?? "You cannot dictate in the app until you add a key or download Parakeet again."
        return "This deletes the download and frees about \(Parakeet.sizeText). Parakeet is turned off: \(after)"
    }

    @ViewBuilder private var status: some View {
        switch parakeet.status {
        case .off, .failed:
            if case .failed(let message) = parakeet.status {
                Text(message).font(.footnote).foregroundStyle(Ink.honey)
            }
            HStack {
                Text("Download, \(Parakeet.sizeText)").foregroundStyle(Ink.text)
                Spacer()
                Button("Download") { parakeet.turnOn() }
                    .buttonStyle(.borderedProminent).tint(Ink.honey).foregroundStyle(Ink.background)
            }
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Downloading, \(fraction.formatted(.percent.precision(.fractionLength(0))))")
                        .foregroundStyle(Ink.text)
                    Spacer()
                    Button("Cancel") { parakeet.cancel() }.buttonStyle(.borderless).foregroundStyle(Ink.honey)
                }
                ProgressView(value: min(max(fraction, 0), 1)).tint(Ink.honey)
                Text("Parakeet is chosen once it is ready.").font(.footnote).foregroundStyle(Ink.secondary)
            }
        case .preparing:
            HStack(spacing: 10) {
                ProgressView()
                Text("Getting it ready for this \(Ink.device)…").foregroundStyle(Ink.text)
            }
        case .ready:
            Toggle("Leave out fillers such as “uh”", isOn: Binding(
                get: { settings.leavesOutFillers }, set: { settings.setLeavesOutFillers($0) }
            ))
            .foregroundStyle(Ink.text).tint(Ink.honey)
            HStack {
                Text("Downloaded, \(Parakeet.sizeText)").foregroundStyle(Ink.secondary)
                Spacer()
                Button("Remove…", role: .destructive) { confirmsRemove = true }
                    .buttonStyle(.borderless).foregroundStyle(Ink.stop)
            }
        }
    }
}
