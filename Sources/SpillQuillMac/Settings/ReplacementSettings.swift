import SwiftUI
import SpillQuillCore

struct ReplacementSettings: View {
    @Bindable var form: ReplacementsForm

    var body: some View {
        Form {
            Section(form.isEditing ? "Edit replacement" : "New replacement") {
                TextField("Heard", text: $form.draft.heard, prompt: Text("What comes back wrong")).onSubmit(form.save)
                TextField("Wanted", text: $form.draft.wanted, prompt: Text("What you want instead")).onSubmit(form.save)
                HStack {
                    Spacer()
                    if form.isEditing { Button("Cancel", action: form.reset) }
                    Button(form.isEditing ? "Save" : "Add", action: form.save).disabled(form.draft.heard.isEmpty)
                }
                ErrorText(message: form.errorMessage)
                NoteText("Fixes words that keep coming back wrong. Leave “Wanted” empty to remove the words.")
            }
            Section("Replacements") {
                if form.replacements.isEmpty { NoteText("No replacements yet") }
                ForEach(form.replacements) { replacement in
                    LabeledContent("\(replacement.heard) → \(replacement.wanted.isEmpty ? "(removed)" : replacement.wanted)") {
                        Button("Edit") { form.edit(replacement) }
                        .accessibilityLabel("Edit \(replacement.heard)")
                        Button("Remove", systemImage: "minus.circle") { form.remove(replacement) }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Remove \(replacement.heard)")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .formStyle(.grouped)
    }
}
