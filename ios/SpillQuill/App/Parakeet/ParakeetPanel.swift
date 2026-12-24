import ParakeetCore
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
            Link("Writing styles: Parakeet Quill, CC BY 4.0", destination: URL(string: "https://huggingface.co/joanfabregat/parakeet-quill")!)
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
            StyleRows(styles: parakeet.styles)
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

/// How Parakeet writes. Its own style is always there, the others are small downloads.
private struct StyleRows: View {
    let styles: StyleChoice
    /// The one whose removal is being confirmed.
    @State private var removing: StyleOption.ID?

    var body: some View {
        Text("Writing style").font(.footnote).foregroundStyle(Ink.secondary)
            .accessibilityAddTraits(.isHeader)
        ForEach(StyleOption.all) { row($0) }
    }

    private func row(_ option: StyleOption) -> some View {
        let isCurrent = styles.current == option.style
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { styles.choose(option.style) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Ink.honey)
                            .opacity(isCurrent ? 1 : 0)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title).foregroundStyle(Ink.text)
                            Text(option.note).font(.footnote).foregroundStyle(Ink.secondary)
                            Text(option.example).font(Ink.words(16)).foregroundStyle(Ink.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(option.title) writing style")
                .accessibilityValue("\(option.note), for example: \(option.example)")
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
                if let style = option.style { button(style, option).font(.subheadline).buttonStyle(.borderless) }
            }
            if let style = option.style { details(style) }
        }
    }

    @ViewBuilder private func button(_ style: WritingStyle, _ option: StyleOption) -> some View {
        switch styles.status(of: style) {
        case .missing:
            Button("Download, \(style.source.size.formatted(.byteCount(style: .file)))") { styles.download(style) }
                .foregroundStyle(Ink.honey)
                .accessibilityLabel("Download \(option.title), \(style.source.size.formatted(.byteCount(style: .file)))")
        case .downloading:
            Button("Cancel") { styles.cancel(style) }.foregroundStyle(Ink.honey)
                .accessibilityLabel("Cancel the download of \(option.title)")
        case .failed:
            Button("Try Again") { styles.download(style) }.foregroundStyle(Ink.honey)
                .accessibilityLabel("Try to download \(option.title) again")
        case .unusable:
            Button("Download Again") { styles.download(style) }.foregroundStyle(Ink.honey)
                .accessibilityLabel("Download \(option.title) again")
        case .ready:
            Button("Remove…", role: .destructive) { removing = option.id }.foregroundStyle(Ink.stop)
                .accessibilityLabel("Remove \(option.title)…")
                .confirmationDialog(
                    "Remove \(option.title)?",
                    isPresented: Binding(get: { removing == option.id }, set: { if !$0 { removing = nil } }),
                    titleVisibility: .visible
                ) {
                    Button("Remove", role: .destructive) { Task { await styles.remove(style) } }
                } message: {
                    Text("The download is deleted from this \(Ink.device)."
                        + (styles.current == style ? " Parakeet goes back to Standard." : ""))
                }
        }
    }

    @ViewBuilder private func details(_ style: WritingStyle) -> some View {
        switch styles.status(of: style) {
        case .downloading(let fraction):
            let part = min(max(fraction, 0), 1)
            ProgressView(value: part).tint(Ink.honey).accessibilityLabel("Downloading")
            Text("Downloading, \(part.formatted(.percent.precision(.fractionLength(0))))."
                + (styles.next == style ? " Used once it is ready." : ""))
                .font(.footnote).foregroundStyle(Ink.secondary)
        case .failed(let message): Text(message).font(.footnote).foregroundStyle(Ink.honey)
        case .unusable:
            Text("This style does not work, so Parakeet writes in Standard.").font(.footnote).foregroundStyle(Ink.honey)
        case .missing, .ready: EmptyView()
        }
    }
}
