import Observation
import SwiftUI
import SpillQuillCore

/// What the Speech to Text page shows.
@MainActor
@Observable
final class VendorSetup {
    enum State {
        case inUse, ready, missing, downloading, preparing, problem
    }

    let settings: AppSettings
    let choice: VendorChoice
    let apiKeys: [APIKeyModel]
    /// Nil on Macs that cannot run it.
    let parakeet: ParakeetModel?
    /// The services whose details are shown.
    var open: Set<Vendor> = []

    init(settings: AppSettings, choice: VendorChoice, apiKeys: [APIKeyModel], parakeet: ParakeetModel?) {
        self.settings = settings
        self.choice = choice
        self.apiKeys = apiKeys
        self.parakeet = parakeet
    }

    /// In the same order as the accuracy figures.
    var vendors: [Vendor] {
        Vendor.byAccuracy(Vendor.allCases.filter { $0 == .parakeet ? parakeet != nil : apiKey($0) != nil })
    }

    func toggle(_ vendor: Vendor) {
        if open.contains(vendor) { open.remove(vendor) } else { open.insert(vendor) }
    }

    func apiKey(_ vendor: Vendor) -> APIKeyModel? { apiKeys.first { $0.vendor == vendor } }

    func state(_ vendor: Vendor) -> State {
        if vendor == choice.current { return .inUse }
        if choice.ready.contains(vendor) { return .ready }
        if vendor == .parakeet {
            return switch parakeet?.status {
            case .downloading: .downloading
            case .preparing: .preparing
            case .failed: .problem
            default: .missing
            }
        }
        return apiKey(vendor)?.isUnreadable == true ? .problem : .missing
    }
}

/// Which vendors are set up, and which one transcribes.
struct VendorSettings: View {
    @Bindable var setup: VendorSetup
    let select: @MainActor (Vendor) -> Void

    var body: some View {
        Form {
            Section("Engines") {
                ForEach(setup.vendors) { vendor in
                    VStack(alignment: .leading, spacing: 0) {
                        row(vendor)
                        if setup.open.contains(vendor) {
                            // Lined up with the name, past the round button.
                            VStack(alignment: .leading, spacing: 12) { details(vendor) }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 30)
                                .padding(.vertical, 10)
                        }
                    }
                }
            }
            Section { AccuracyNote() }
        }
        .formStyle(.grouped)
    }

    /// The round button picks the engine, a click on the name shows its details.
    private func row(_ vendor: Vendor) -> some View {
        let choice = setup.choice
        let isCurrent = vendor == choice.current
        let isOpen = setup.open.contains(vendor)
        return HStack(spacing: 12) {
            Button { select(vendor) } label: {
                Image(systemName: isCurrent ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(!choice.ready.contains(vendor))
            .accessibilityLabel("Use \(vendor.name)")
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            Button { setup.toggle(vendor) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(vendor.name)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                    }
                    Text(vendor.modelName).font(.callout).foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Hides the details" : "Shows the details")
            Spacer()
            Text(vendor.accuracyLabel)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            StateBadge(state: setup.state(vendor))
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private func details(_ vendor: Vendor) -> some View {
        if let apiKey = setup.apiKey(vendor) {
            APIKeyDetails(apiKey: apiKey, choice: setup.choice)
        } else if let parakeet = setup.parakeet {
            ParakeetDetails(model: parakeet, choice: setup.choice, settings: setup.settings)
        }
    }
}

private struct StateBadge: View {
    let state: VendorSetup.State

    var body: some View {
        let (text, color): (String, Color) = switch state {
        case .inUse: ("In use", .green)
        case .ready: ("Ready", .blue)
        case .missing: ("Not configured", .gray)
        case .downloading: ("Downloading", .orange)
        case .preparing: ("Preparing", .orange)
        case .problem: ("Problem", .red)
        }
        // The color is only in the background, so that the text stays readable.
        Text(text)
            .font(.callout.weight(.medium))
            .foregroundStyle(state == .missing ? .secondary : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(color.opacity(state == .missing ? 0.15 : 0.35), in: .capsule)
    }
}

private struct APIKeyDetails: View {
    @Bindable var apiKey: APIKeyModel
    let choice: VendorChoice

    var body: some View {
        let vendor = apiKey.vendor
        Group {
            APIKeyFields(apiKey: apiKey, submit: save)
            HStack {
                Link("Get a key from \(vendor.name)", destination: vendor.keyPage)
                Spacer()
                if apiKey.hasSavedKey {
                    Button("Remove…", role: .destructive) { apiKey.asksToRemove = true }
                }
                Button("Test & Save", action: save).disabled(!apiKey.canSave)
            }
            APIKeyStatus(status: apiKey.status)
            NoteText(vendor.note)
        }
        .confirmationDialog("Send your dictations to \(vendor.name)?", isPresented: $apiKey.asksToSend) {
            Button("Allow") { Task { await apiKey.testAndSave() } }
        } message: {
            Text(vendor.sendingNotice + " To stop, choose another service or remove the key.")
        }
        .confirmationDialog("Remove the \(vendor.name) key?", isPresented: $apiKey.asksToRemove) {
            Button(apiKey.removesEverywhere ? "Remove Everywhere" : "Remove", role: .destructive) { apiKey.remove() }
        } message: {
            Text(choice.messageAfterRemoving(vendor) + (apiKey.removesEverywhere
                ? " It is also removed from your other devices, because API keys sync with iCloud Keychain. To keep it "
                    + "there, turn off Include API keys under General first."
                : ""))
        }
    }

    private func save() {
        Task { await apiKey.submit() }
    }
}

struct APIKeyFields: View {
    @Bindable var apiKey: APIKeyModel
    let submit: @MainActor () -> Void

    var body: some View {
        if apiKey.needsEndpoint { region }
        SecureField(
            apiKey.hasSavedKey ? "New key" : "Key", text: $apiKey.draft, prompt: Text(apiKey.vendor.keyPrompt)
        )
        .onSubmit(submit)
    }

    @ViewBuilder private var region: some View {
        Picker("Region", selection: $apiKey.region) {
            if apiKey.region == .none { Text("Choose…").tag(APIKeyModel.RegionChoice.none) }
            ForEach(MicrosoftRegion.all) { Text($0.name).tag(APIKeyModel.RegionChoice.region($0.id)) }
            Divider()
            Text("Other Endpoint…").tag(APIKeyModel.RegionChoice.custom)
        }
        if apiKey.region == .custom {
            TextField("Endpoint", text: $apiKey.customEndpoint, prompt: Text("https://….cognitiveservices.azure.com"))
                .autocorrectionDisabled()
        }
        NoteText("The region of your Foundry resource in Azure. Only these offer MAI-Transcribe.")
    }
}

struct APIKeyStatus: View {
    let status: APIKeyModel.Status

    var body: some View {
        switch status {
        case .idle: EmptyView()
        case .testing: ProgressView("Testing the key…").controlSize(.small)
        case .saved: Label("The key works and was saved.", systemImage: "checkmark.circle").foregroundStyle(.green)
        case .removed: NoteText("The key was removed.")
        case .failed(let message): ErrorText(message: message)
        }
    }
}

private struct ParakeetDetails: View {
    @Bindable var model: ParakeetModel
    let choice: VendorChoice
    let settings: AppSettings

    var body: some View {
        Group {
            switch model.status {
            case .off, .failed:
                if case .failed(let message) = model.status { ErrorText(message: message) }
                HStack {
                    Text("Download, \(ParakeetModel.size.formatted(.byteCount(style: .file)))")
                    Spacer()
                    Button("Turn On") { model.turnOn() }
                }
            case .downloading(let fraction):
                let part = min(max(fraction, 0), 1)
                LabeledContent("Downloading", value: part.formatted(.percent.precision(.fractionLength(0))))
                ProgressView(value: part)
                Button("Cancel") { model.cancel() }
            case .preparing:
                ProgressView("Preparing for this Mac. This can take a few minutes.").controlSize(.small)
            case .ready:
                HStack {
                    Toggle("Leave out fillers such as “uh”", isOn: Binding(
                        get: { settings.leavesOutFillers }, set: { settings.setLeavesOutFillers($0) }
                    ))
                    .toggleStyle(.checkbox)
                    Spacer()
                    Button("Remove…", role: .destructive) { model.asksToRemove = true }
                }
            }
            NoteText("Free, private and works offline: your voice never leaves this Mac. It knows 25 European "
                + "languages, and makes more mistakes than the online services, above all with names.")
            Link("Parakeet Ultra by NVIDIA and Moondream, CC BY 4.0",
                 destination: URL(string: "https://huggingface.co/moondream/parakeet-ultra")!)
                .font(.callout)
        }
        .confirmationDialog("Remove Parakeet?", isPresented: $model.asksToRemove) {
            Button("Remove", role: .destructive) { Task { await model.remove() } }
        } message: {
            Text("The download is deleted from this Mac. " + choice.messageAfterRemoving(.parakeet))
        }
    }
}

extension VendorChoice {
    func messageAfterRemoving(_ vendor: Vendor) -> String {
        guard let next = next(without: vendor) else { return "You cannot dictate until you set up a service again." }
        return next == .parakeet ? "Dictations will be transcribed on this Mac." : "Dictations will be sent to \(next.name)."
    }
}

extension Vendor {
    /// What the user agrees to with the first key.
    var sendingNotice: String {
        "When you use this service, SpillQuill sends it the audio of each dictation, your languages and your "
            + "personal dictionary, to turn your speech into text. \(name) handles them under its own terms."
    }

    fileprivate var keyPrompt: String {
        switch self {
        case .openAI: "sk-…"
        case .microsoft: "Key 1 or key 2 of your resource"
        case .google, .parakeet: "Your key"
        }
    }

    var keyPage: URL {
        switch self {
        case .openAI: URL(string: "https://platform.openai.com/api-keys")!
        case .microsoft: URL(string: "https://learn.microsoft.com/azure/ai-services/speech-service/mai-transcribe")!
        case .google: URL(string: "https://aistudio.google.com/apikey")!
        case .parakeet: URL(string: "https://huggingface.co/moondream/parakeet-ultra")!
        }
    }

    var note: String {
        switch self {
        case .openAI: "You pay OpenAI directly for what you use."
        case .microsoft: "Needs an Azure account with a Foundry resource. You pay Microsoft directly for what you use."
        case .google:
            "You pay Google directly for what you use. On Google’s free plan, Google may use your recordings to "
                + "improve its products. Turn on billing to avoid that."
        case .parakeet: ""
        }
    }
}
