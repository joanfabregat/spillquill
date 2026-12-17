import SwiftUI
import SpillQuillCore

struct VocabularySettings: View {
    @Bindable var form: VocabularyForm
    @FocusState private var isTyping: Bool

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Name or term", text: $form.term, prompt: Text("Add a name or term"))
                        .labelsHidden()
                        .focused($isTyping)
                        .onSubmit(add)
                        .onChange(of: form.term) { form.termChanged() }
                    Button("Add", action: add).disabled(form.term.isEmpty)
                }
                if form.errorMessage == nil {
                    NoteText("Press Return to add. To add several at once, separate them with commas or paste a list.")
                }
                ErrorText(message: form.errorMessage)
            }
            Section {
                if form.terms.isEmpty {
                    NoteText("Add the names and words that SpillQuill should recognize.")
                } else {
                    TagLayout {
                        ForEach(form.terms, id: \.self) { term in
                            TermTag(term: term, isRecent: form.recent.contains(term)) { form.remove(term) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                HStack {
                    Text("Your terms")
                    Spacer()
                    if !form.terms.isEmpty {
                        Text(form.terms.count == 1 ? "1 term" : "\(form.terms.count) terms")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                NoteText("Terms are hints, not rules. A few relevant ones work better than a long list, "
                    + "which can make words appear that you did not say.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .undoesRemovals(form.removals, isTyping: $isTyping, name: { $0 }, restore: form.restore)
    }

    private func add() {
        form.add()
        isTyping = true
    }
}

private struct TermTag: View {
    let term: String
    let isRecent: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Text(term).lineLimit(1).truncationMode(.tail).help(term)
            Button("Remove", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .imageScale(.small)
                .frame(width: 20, height: 20)
                .contentShape(.rect)
                .help("Remove")
                .accessibilityLabel("Remove \(term)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .background(isRecent ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.quaternary), in: .rect(cornerRadius: 8))
    }
}
