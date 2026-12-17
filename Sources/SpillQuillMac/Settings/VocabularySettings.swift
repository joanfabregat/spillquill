import SwiftUI
import SpillQuillCore

struct VocabularySettings: View {
    @Bindable var form: VocabularyForm

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Name or term", text: $form.term, prompt: Text("A person, product or project")).onSubmit(form.add)
                    Button("Add", action: form.add).disabled(form.term.isEmpty)
                }
                ErrorText(message: form.errorMessage)
                NoteText("Terms are hints, not rules. A few relevant ones work better than a long list, "
                    + "which can make words appear that you did not say.")
            }
            Section("Terms") {
                if form.terms.isEmpty { NoteText("No terms yet") }
                ForEach(form.terms, id: \.self) { term in
                    LabeledContent(term) {
                        Button("Remove", systemImage: "minus.circle") { form.remove(term) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(term)")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
