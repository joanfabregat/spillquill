import SwiftUI

/// One text, which can be copied, shared, or added to. Each dictation in it can be tapped to copy or delete it.
struct TranscriptView: View {
    let model: AppModel
    let transcript: Transcript
    @State private var copied = false
    @State private var selected: Int?
    @State private var lit: Int?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(transcript.pieces.enumerated()), id: \.offset) { index, piece in
                            part(piece, at: index)
                        }
                    }
                    Text(transcript.caption).font(.footnote).foregroundStyle(Ink.secondary)
                    Text(transcript.pieces.count > 1 ? "Tap a part to copy or delete it." : "Tap the text to copy or delete it.")
                        .font(.footnote).foregroundStyle(Ink.secondary.opacity(0.7))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)
            }
            Ink.line.frame(height: 1)
            HStack(spacing: 0) {
                Button {
                    UIPasteboard.general.string = transcript.text
                    copied = true
                } label: {
                    action(copied ? "Copied" : "Copy") { symbol(copied ? "checkmark" : "doc.on.doc") }
                }
                .buttonStyle(.plain)
                ShareLink(item: transcript.text) { action("Share") { symbol("square.and.arrow.up") } }
                    .buttonStyle(.plain)
                Button { model.record(addingTo: transcript) } label: {
                    action("Add more") { RecordButtonFace(diameter: 56) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add more to this text")
            }
            .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 8)
        }
        .background(Ink.background)
        .toolbarBackground(Ink.background, for: .navigationBar)
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
        .sensoryFeedback(.selection, trigger: selected)
        .onChange(of: transcript.text) { copied = false; selected = nil }
        .onAppear(perform: showAdded)
        .onChange(of: model.justAdded?.index) { showAdded() }
    }

    private func part(_ piece: String, at index: Int) -> some View {
        let isSelected = selected == index
        return Text(piece)
            .font(Ink.words(27)).foregroundStyle(Ink.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(
                Ink.honey.opacity(isSelected ? 0.22 : lit == index ? 0.16 : 0),
                in: .rect(cornerRadius: 8)
            )
            .padding(.horizontal, -8)
            .contentShape(.rect)
            .onTapGesture { selected = isSelected ? nil : index }
            .popover(isPresented: Binding(get: { isSelected }, set: { if !$0, selected == index { selected = nil } }),
                     attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                menu(piece, at: index).presentationCompactAdaptation(.popover)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows Copy and Delete")
    }

    private func menu(_ piece: String, at index: Int) -> some View {
        HStack(spacing: 0) {
            Button {
                UIPasteboard.general.string = piece
                selected = nil
            } label: { Label("Copy", systemImage: "doc.on.doc").padding(.horizontal, 16).frame(height: 44) }
            Ink.line.frame(width: 1, height: 26)
            Button(role: .destructive) {
                selected = nil
                withAnimation { model.delete(part: index, of: transcript.id) }
            } label: { Label("Delete", systemImage: "trash").padding(.horizontal, 16).frame(height: 44) }
                .foregroundStyle(Ink.stop)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Ink.text)
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 4)
    }

    /// Lights up the part that Add more just added, then lets it fade.
    private func showAdded() {
        guard let added = model.justAdded, added.id == transcript.id else { return }
        model.justAdded = nil
        lit = added.index
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.easeOut(duration: 0.8)) { lit = nil }
        }
    }

    /// The same size for every action, so the three line up.
    private func action(_ title: String, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: 6) {
            icon().frame(width: 56, height: 56)
            Text(title).font(.caption.weight(.medium)).foregroundStyle(Ink.text)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 21)).foregroundStyle(Ink.text)
            .frame(width: 56, height: 56).background(Ink.card, in: .circle)
    }
}
