import SwiftUI

struct SettingsView: View {
    let model: AppModel

    /// One name when the app and the keyboard use the same engine, both otherwise.
    private var engineSummary: String {
        let app = model.services.engine
        let keyboard = model.services.vendors.current
        if app == keyboard { return app?.name ?? "Not set up" }
        return "App: \(app?.name ?? "none"), Keyboard: \(keyboard?.name ?? "none")"
    }

    var body: some View {
        let services = model.services
        let settings = services.settings
        List {
            Section {
                row(.keyboard, "Keyboard", Tile(symbol: "keyboard", color: Ink.honey, foreground: Ink.background))
            }
            Section {
                row(.service, "Speech to Text", Tile(symbol: "waveform", color: Color(hex: 0x2F74E0)),
                    value: engineSummary)
                row(.languages, "Languages", Tile(symbol: "globe", color: Color(hex: 0x1D8A7A)),
                    value: settings.languages.isEmpty ? "Any"
                        : settings.languages.map { TranscriptionLanguage.name(of: $0) }.formatted(.list(type: .and)))
                row(.dictionary, "Personal Dictionary", Tile(symbol: "book.closed", color: Ink.honey, foreground: Ink.background),
                    value: "\(settings.vocabulary.count)")
                row(.replacements, "Replacements", Tile(symbol: "arrow.left.arrow.right", color: Color(hex: 0xB4532A)),
                    value: "\(settings.replacements.count)")
            }
            Section {
                row(.sync, "iCloud sync", Tile(symbol: "icloud", color: Color(hex: 0x5B8DEF)),
                    value: model.sync.isOn ? "On" : "Off")
            }
            Section {
                row(.privacy, "Privacy", Tile(symbol: "hand.raised.fill", color: Color(hex: 0x4A6FD8)))
                row(.about, "About SpillQuill", Tile(symbol: "info", color: Color(hex: 0x6B7891)))
            }
        }
        .inkList()
        .navigationTitle("Settings")
    }

    private func row(_ route: Route, _ title: String, _ tile: Tile, value: String = "") -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                tile
                Text(title).foregroundStyle(Ink.text)
                Spacer()
                Text(value).foregroundStyle(Ink.secondary).lineLimit(1)
            }
        }
        .inkRow()
    }
}

// MARK: - Privacy

/// Like the Mac app's Privacy pane: what leaves the iPhone, how many texts are kept, and clearing them.
struct PrivacyView: View {
    let model: AppModel
    @State private var asksToClear = false
    @State private var asksToReset = false
    @State private var errorMessage: String?

    var body: some View {
        let history = model.services.history
        List {
            Section {
                Text("When you stop a dictation, its audio, your languages and your personal dictionary are sent to "
                    + "\(model.services.vendors.current?.name ?? "the service you choose") with your own key"
                    + (model.sync.isOn ? "." : ". They are sent nowhere else."))
                if model.sync.isOn {
                    Text("Your personal dictionary, replacements and languages are also kept in your own iCloud account, "
                        + "to sync them. You can turn that off under iCloud sync.")
                    if model.keySync.isSyncing {
                        Text("Your API keys are kept in iCloud Keychain, which encrypts them end to end, so Apple can’t read them.")
                    }
                }
                Text("The keyboard never sends or stores what you type.")
            } header: { header("What leaves your \(Ink.device)") }
            .foregroundStyle(Ink.text).inkRow()
            Section {
                Link(destination: URL(string: "https://spillquill.joanfabregat.com/privacy")!) {
                    HStack(spacing: 12) {
                        Tile(symbol: "doc.text.fill", color: Color(hex: 0x6B7891))
                        Text("Privacy policy").foregroundStyle(Ink.text)
                        Spacer()
                        Image(systemName: "arrow.up.right").foregroundStyle(Ink.secondary)
                    }
                }
                .inkRow()
            }
            Section {
                Picker(selection: Binding(get: { history.limit }, set: setLimit)) {
                    ForEach(HistoryStore.limits, id: \.self) { Text("\($0)").tag($0) }
                } label: {
                    HStack(spacing: 12) {
                        Tile(symbol: "text.bubble.fill", color: Color(hex: 0x2F74E0))
                        Text("Transcripts to keep").foregroundStyle(Ink.text)
                    }
                }
                .tint(Ink.secondary)
                .inkRow()
                Button("Clear History…", role: .destructive) { asksToClear = true }
                    .foregroundStyle(history.transcripts.isEmpty ? Ink.secondary : Ink.stop)
                    .disabled(history.transcripts.isEmpty)
                    .inkRow()
                Button("Reset Statistics…", role: .destructive) { asksToReset = true }
                    .foregroundStyle(model.services.usage.entries.isEmpty ? Ink.secondary : Ink.stop)
                    .disabled(model.services.usage.entries.isEmpty)
                    .inkRow()
            } header: {
                header("History")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("They are kept on this \(Ink.device) only, for the app and the keyboard. Audio is deleted once it is "
                        + "transcribed. If that fails, it is kept for an hour so that you can retry.")
                    Text("Statistics are kept on this \(Ink.device) too. They are only numbers: words and time for each day and service.")
                    if let errorMessage { Text(errorMessage).foregroundStyle(Ink.stop) }
                }
                .foregroundStyle(Ink.secondary)
            }
        }
        .inkList()
        .navigationTitle("Privacy")
        .confirmationDialog("Clear the history?", isPresented: $asksToClear, titleVisibility: .visible) {
            Button("Clear History", role: .destructive, action: clear)
        } message: {
            Text("The saved transcripts will be deleted. This cannot be undone.")
        }
        .confirmationDialog("Reset the statistics?", isPresented: $asksToReset, titleVisibility: .visible) {
            Button("Reset Statistics", role: .destructive, action: reset)
        } message: {
            Text("All counts will be deleted and start again from zero. This cannot be undone.")
        }
    }

    private func header(_ text: String) -> some View {
        Text(text).foregroundStyle(Ink.secondary)
    }

    private func setLimit(_ limit: Int) {
        model.services.defaults.set(limit, forKey: Services.historyLimitKey)
        do { try model.services.history.setLimit(limit); errorMessage = nil } catch { errorMessage = error.localizedDescription }
    }

    private func clear() {
        do { try model.services.history.clear(); errorMessage = nil } catch { errorMessage = error.localizedDescription }
    }

    private func reset() {
        do { try model.services.usage.clear(); errorMessage = nil } catch { errorMessage = error.localizedDescription }
    }
}

// MARK: - Service

/// Which engine the app and the keyboard use, then each engine's setup, unfolding as on the Mac. The keyboard can
/// only use an online engine: iOS gives keyboards too little memory for Parakeet.
struct ServiceView: View {
    let model: AppModel
    @State private var open: Vendor?

    var body: some View {
        List {
            Section {
                useRow(
                    title: "In the app", detail: "When you tap the microphone here",
                    tile: Tile(symbol: "mic.fill", color: Ink.honey, foreground: Ink.background),
                    menu: appMenu, current: model.services.engine
                )
                useRow(
                    title: "In the keyboard", detail: "In any other app",
                    tile: Tile(symbol: "keyboard", color: .blue),
                    menu: keyboardMenu, current: model.services.vendors.current
                )
            } header: {
                Text("Use")
            }
            Section {
                ForEach(Vendor.byAccuracy(Vendor.allCases)) { vendor in
                    row(vendor)
                    if open == vendor {
                        if vendor == .parakeet {
                            ParakeetPanel(parakeet: model.parakeet, settings: model.services.settings, online: model.services.appOnline.current)
                        } else {
                            KeyPanel(services: model.services, vendor: vendor) { _ in withAnimation { open = nil } }
                        }
                    }
                }
            } header: {
                Text("Engines")
            } footer: {
                Explanation(symbol: "lock", text: "Keys stay in your Keychain. Recordings go only to the engine you choose.")
                    .padding(.top, 8)
            }
        }
        .inkList()
        .navigationTitle("Speech to Text")
    }

    private func isReady(_ vendor: Vendor) -> Bool {
        vendor == .parakeet ? model.parakeet.status == .ready : model.services.vendors.ready.contains(vendor)
    }

    // MARK: Use

    private func useRow(title: String, detail: String, tile: Tile, menu: some View, current: Vendor?) -> some View {
        HStack(spacing: 12) {
            tile
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Ink.text)
                Text(detail).font(.footnote).foregroundStyle(Ink.secondary)
            }
            Spacer()
            Menu {
                menu
            } label: {
                HStack(spacing: 4) {
                    Text(current?.name ?? "Choose")
                    Image(systemName: "chevron.up.chevron.down").font(.footnote)
                }
                .foregroundStyle(current == nil ? Ink.secondary : Ink.honey)
                .fontWeight(.semibold)
            }
        }
        .padding(.vertical, 2)
        .inkRow()
    }

    @ViewBuilder private var appMenu: some View {
        let chosen = model.services.engine
        ForEach(Vendor.byAccuracy(Vendor.allCases)) { vendor in
            Button {
                if vendor == .parakeet {
                    model.parakeet.isUsed = true
                } else {
                    model.parakeet.isUsed = false
                    model.services.appOnline.select(vendor)
                }
            } label: {
                if vendor == chosen { Label(vendor.name, systemImage: "checkmark") } else { Text(vendor.name) }
                if !isReady(vendor) { Text(vendor == .parakeet ? "Download it first" : "Add a key first") }
            }
            .disabled(!isReady(vendor))
        }
    }

    @ViewBuilder private var keyboardMenu: some View {
        let chosen = model.services.vendors.current
        ForEach(Vendor.byAccuracy(Vendor.allCases)) { vendor in
            Button {
                model.services.vendors.select(vendor)
            } label: {
                if vendor == chosen { Label(vendor.name, systemImage: "checkmark") } else { Text(vendor.name) }
                if vendor == .parakeet { Text("In the app only") } else if !isReady(vendor) { Text("Add a key first") }
            }
            .disabled(vendor == .parakeet || !isReady(vendor))
        }
    }

    // MARK: Engines

    private func row(_ vendor: Vendor) -> some View {
        let isOpen = open == vendor
        return Button {
            withAnimation(.snappy) { open = isOpen ? nil : vendor }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(vendor.name).font(.headline).foregroundStyle(Ink.text)
                        if vendor == .parakeet {
                            Text("In the app only")
                                .font(.caption.weight(.semibold)).foregroundStyle(Ink.background)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Ink.honey, in: .capsule)
                        }
                    }
                    Text("\(vendor.accuracyText), \(price(vendor))").font(.footnote).foregroundStyle(Ink.secondary)
                }
                Spacer()
                state(vendor)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(isOpen ? "Hides the options" : "Shows the options")
        .inkRow()
    }

    private func price(_ vendor: Vendor) -> String {
        vendor == .parakeet
            ? "free, on this \(Ink.device), offline"
            : "about \((vendor.dollarsPerMinute * 60).formatted(.currency(code: "USD").precision(.fractionLength(2)))) an hour"
    }

    @ViewBuilder private func state(_ vendor: Vendor) -> some View {
        if vendor == .parakeet {
            switch model.parakeet.status {
            case .ready: status("Downloaded", symbol: "checkmark", done: true)
            case .downloading(let fraction): status(fraction.formatted(.percent.precision(.fractionLength(0))), symbol: "arrow.down", done: false)
            case .preparing: status("Preparing", symbol: "hourglass", done: false)
            case .off, .failed: status("Not downloaded", symbol: nil, done: false)
            }
        } else if model.services.hasKey(vendor) {
            status("Key saved", symbol: "key", done: true)
        } else {
            status("No key", symbol: nil, done: false)
        }
    }

    private func status(_ title: String, symbol: String?, done: Bool) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(done ? Ink.good : Ink.secondary)
        .fixedSize()
    }
}

/// An online engine's options, unfolded under its row: the key, and for Microsoft the region.
struct KeyPanel: View {
    let services: Services
    let vendor: Vendor
    /// Called with true once the key is tested and saved, with false once it is removed.
    let done: (Bool) -> Void
    @State private var form: KeyForm
    @State private var confirmsRemove = false
    /// Keys sync, so removing one here removes it on the other devices too.
    private var removesEverywhere: Bool { KeySync.syncs(suiteName: Services.group)() }

    init(services: Services, vendor: Vendor, done: @escaping (Bool) -> Void) {
        self.services = services
        self.vendor = vendor
        self.done = done
        _form = State(initialValue: KeyForm(services: services, vendor: vendor))
    }

    var body: some View {
        Group {
            KeyFields(form: form)
            if let error = form.error {
                Text(error).font(.footnote).foregroundStyle(Ink.honey)
            }
            HStack {
                if let link = form.help {
                    Link("How do I get a key?", destination: link).font(.footnote).foregroundStyle(Ink.honey)
                }
                Spacer()
                if services.hasKey(vendor) {
                    Button("Remove key", role: .destructive) { confirmsRemove = true }
                        .buttonStyle(.borderless).foregroundStyle(Ink.stop)
                }
                Button {
                    Task { if await form.save() { done(true) } }
                } label: {
                    if form.isTesting { ProgressView() } else { Text(services.hasKey(vendor) ? "Test and replace" : "Test and save") }
                }
                .buttonStyle(.borderedProminent).tint(Ink.honey).foregroundStyle(Ink.background)
                .disabled(!form.canSave || form.isTesting)
            }
        }
        .inkRow()
        .confirmationDialog("Remove the \(vendor.name) key?", isPresented: $confirmsRemove, titleVisibility: .visible) {
            Button(removesEverywhere ? "Remove everywhere" : "Remove", role: .destructive) {
                try? services.deleteKey(for: vendor)
                done(false)
            }
        } message: {
            Text(removesEverywhere
                ? "API keys sync with iCloud Keychain, so this also removes it from your other devices. To keep it there, turn off API keys under iCloud sync first."
                : "You can paste it again at any time.")
        }
    }
}

/// The key, and for Microsoft the region, shared by settings and the first setup.
@MainActor
@Observable
final class KeyForm {
    static let otherRegion = "other"
    let vendor: Vendor
    var key = ""
    var region = ""
    var endpoint = ""
    private(set) var isTesting = false
    private(set) var error: String?
    private let services: Services

    init(services: Services, vendor: Vendor) {
        self.services = services
        self.vendor = vendor
        let saved = services.settings.microsoftEndpoint
        if saved.isEmpty || MicrosoftRegion.all.contains(where: { $0.id == saved }) {
            region = saved
        } else {
            region = Self.otherRegion
            endpoint = saved
        }
    }

    var address: String { region == Self.otherRegion ? endpoint : region }
    var canSave: Bool { !key.trimmingCharacters(in: .whitespaces).isEmpty && (vendor != .microsoft || !address.isEmpty) }

    var help: URL? {
        switch vendor {
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        case .google: URL(string: "https://aistudio.google.com/apikey")
        case .microsoft: URL(string: "https://portal.azure.com")
        case .parakeet: nil
        }
    }

    /// True once the service accepted the key and it was saved.
    func save() async -> Bool {
        isTesting = true
        error = nil
        defer { isTesting = false }
        do {
            try await services.save(key: key, for: vendor, endpoint: address)
            return true
        } catch let reason as TranscriptionError {
            error = VendorError(vendor: vendor, reason: reason).localizedDescription
        } catch {
            self.error = error.localizedDescription
        }
        return false
    }
}

struct KeyFields: View {
    @Bindable var form: KeyForm

    var body: some View {
        SecureField("Paste your \(form.vendor.name) key", text: $form.key)
            .textContentType(.password)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
        if form.vendor == .microsoft {
            Picker("Region", selection: $form.region) {
                Text("Choose").tag("")
                ForEach(MicrosoftRegion.all) { Text($0.name).tag($0.id) }
                Text("Other endpoint").tag(KeyForm.otherRegion)
            }
            if form.region == KeyForm.otherRegion {
                TextField("https://…cognitiveservices.azure.com", text: $form.endpoint)
                    .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
            }
        }
    }
}

// MARK: - Words

struct LanguagesView: View {
    let settings: AppSettings
    @State private var query = ""

    var body: some View {
        List {
            Section {
                ForEach(TranscriptionLanguage.search(query), id: \.self) { code in
                    let chosen = settings.languages.contains(code)
                    Button {
                        var codes = settings.languages
                        if chosen { codes.removeAll { $0 == code } } else { codes.append(code) }
                        try? settings.setLanguages(codes)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(TranscriptionLanguage.name(of: code)).foregroundStyle(Ink.text)
                                Text(TranscriptionLanguage.nativeName(of: code)).font(.footnote).foregroundStyle(Ink.secondary)
                            }
                            Spacer()
                            if chosen { Image(systemName: "checkmark").foregroundStyle(Ink.honey) }
                        }
                    }
                    .inkRow()
                }
            } header: {
                Text("Choose the languages you speak. With none, the service guesses.")
                    .textCase(nil).font(.subheadline).foregroundStyle(Ink.secondary)
            }
        }
        .inkList()
        .navigationTitle("Languages")
        .searchable(text: $query, prompt: "Search languages")
    }
}

struct DictionaryView: View {
    let settings: AppSettings
    @State private var term = ""
    @State private var error: String?

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Add a name or word", text: $term).onSubmit(add).submitLabel(.done)
                    Button("Add", systemImage: "plus", action: add)
                        .labelStyle(.iconOnly).font(.title3).foregroundStyle(Ink.honey)
                        .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .inkRow()
            } header: {
                Text("Names and unusual words, so they’re spelled right.")
                    .textCase(nil).font(.subheadline).foregroundStyle(Ink.secondary)
            } footer: {
                if let error { Text(error).foregroundStyle(Ink.honey) }
            }
            Section {
                ForEach(settings.vocabulary, id: \.self) { word in
                    Text(word).font(Ink.words(19)).foregroundStyle(Ink.text).inkRow()
                }
                .onDelete { offsets in offsets.map { settings.vocabulary[$0] }.forEach(settings.removeTerm) }
            }
        }
        .inkList()
        .navigationTitle("Personal Dictionary")
    }

    private func add() {
        do {
            try settings.addTerm(term)
            term = ""
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ReplacementsView: View {
    let settings: AppSettings
    @State private var heard = ""
    @State private var wanted = ""
    @State private var error: String?

    var body: some View {
        List {
            Section {
                TextField("When it hears", text: $heard).inkRow()
                TextField("Write", text: $wanted).inkRow()
                Button("Add a replacement", systemImage: "plus", action: add)
                    .foregroundStyle(Ink.honey)
                    .disabled(heard.trimmingCharacters(in: .whitespaces).isEmpty)
                    .inkRow()
            } header: {
                Text("When SpillQuill keeps hearing one thing, write another.")
                    .textCase(nil).font(.subheadline).foregroundStyle(Ink.secondary)
            } footer: {
                if let error { Text(error).foregroundStyle(Ink.honey) }
            }
            Section {
                ForEach(settings.replacements) { replacement in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("When it hears “\(replacement.heard)”").font(.footnote).foregroundStyle(Ink.secondary)
                        Text(replacement.wanted).font(Ink.words(19)).foregroundStyle(Ink.text)
                    }
                    .inkRow()
                }
                .onDelete { offsets in
                    offsets.map { settings.replacements[$0].id }.forEach { settings.removeReplacement(id: $0) }
                }
            }
        }
        .inkList()
        .navigationTitle("Replacements")
    }

    private func add() {
        do {
            try settings.saveReplacement(Replacement(heard: heard, wanted: wanted))
            heard = ""
            wanted = ""
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Other

struct SyncView: View {
    let sync: SettingsSync
    let keySync: KeySync
    let cloud: ICloudStore
    let services: Services
    @State private var isAsking = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { sync.isOn }, set: { $0 ? sync.turnOn() : sync.turnOff(); keySync.settingsSyncChanged(); services.reloadKeys() })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Words and languages").foregroundStyle(Ink.text)
                        Text("Personal Dictionary, replacements and languages").font(.footnote).foregroundStyle(Ink.secondary)
                    }
                }
                .tint(Ink.honey)
                .inkRow()
                if sync.isOn {
                    Toggle(isOn: Binding(get: { keySync.isOn }, set: { $0 ? keySync.turnOn() : keySync.turnOff(); services.reloadKeys() })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("API keys").foregroundStyle(Ink.text)
                            Text("Through iCloud Keychain").font(.footnote).foregroundStyle(Ink.secondary)
                        }
                    }
                    .tint(Ink.honey)
                    .inkRow()
                    Button(action: syncNow) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sync Now").foregroundStyle(Ink.honey)
                                TimelineView(.periodic(from: .now, by: 30)) { context in
                                    Text(lastSynced(at: context.date)).font(.footnote).foregroundStyle(Ink.secondary)
                                }
                            }
                            Spacer()
                            if isAsking { ProgressView().tint(Ink.secondary) }
                        }
                    }
                    .disabled(isAsking)
                    .inkRow()
                }
            } footer: {
                VStack(alignment: .leading, spacing: 12) {
                    if sync.isOn {
                        Text("SpillQuill syncs by itself. Sync Now asks iOS to sync soon, but iOS may take a few minutes to send changes to your other devices.")
                            .font(.subheadline).foregroundStyle(Ink.secondary)
                    }
                    switch sync.problem {
                    case .full: Text("iCloud is full, so changes stay on this \(Ink.device).").foregroundStyle(Ink.honey)
                    case .needsUpdate:
                        Text("Another device has a newer SpillQuill. Update this one to keep syncing.").foregroundStyle(Ink.honey)
                    case nil: EmptyView()
                    }
                    Explanation(symbol: "icloud", text: "The same settings as SpillQuill on your Mac, once both use iCloud.")
                    Explanation(symbol: "lock", text: "Keys sync only through iCloud Keychain. It encrypts them end to end, so Apple can’t read them. They reach your devices that have iCloud Keychain on.")
                    Explanation(symbol: "info.circle", text: "Transcripts and recordings are never synced.")
                }
                .padding(.top, 8)
            }
        }
        .inkList()
        .navigationTitle("iCloud sync")
    }

    private func syncNow() {
        isAsking = true
        // The same as SettingsSync.syncNow(), which the Mac app adds; switch to it once that is merged.
        sync.start()
        Task {
            try? await Task.sleep(for: .seconds(1))
            isAsking = false
        }
    }

    private func lastSynced(at now: Date) -> String {
        guard cloud.isAvailable else { return "This \(Ink.device) is not signed in to iCloud" }
        guard let date = cloud.lastSync else { return "Not synced yet on this \(Ink.device)" }
        if now.timeIntervalSince(date) < 60 { return "Last synced just now" }
        return "Last synced " + date.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }
}

/// The letters, and the steps that only Settings can do. The keyboard cannot open the app or Settings, so it sends
/// people here.
struct KeyboardSetupView: View {
    let defaults: UserDefaults
    @State private var letters: LetterMode
    @State private var layout: LetterLayout

    init(defaults: UserDefaults) {
        self.defaults = defaults
        _letters = State(initialValue: .saved(in: defaults))
        _layout = State(initialValue: .saved(in: defaults))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 0) {
                    choice("Letters", selection: $letters, name: \.name)
                    if letters != .off {
                        Ink.line.frame(height: 1).padding(.leading, 16)
                        choice("Layout", selection: $layout, name: \.name)
                    }
                }
                .background(Ink.card, in: .rect(cornerRadius: 16))
                Text("Type in the SpillQuill keyboard too, for example to correct a word. Hold a letter for its accents, and the space bar to move the cursor.")
                    .font(.subheadline).foregroundStyle(Ink.secondary)
                Text("Set up").font(.title3.weight(.semibold)).foregroundStyle(Ink.text).padding(.top, 8)
                Text("iOS asks you to do this part in Settings.")
                    .font(.body).foregroundStyle(Ink.secondary)
                KeyboardSteps()
                Explanation(symbol: "lock", text: "Full Access lets the keyboard send your voice to the service you chose. SpillQuill never sends or stores what you type.")
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "Open Settings") { openSettings() }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .background(Ink.background)
        }
        .background(Ink.background)
        .navigationTitle("Keyboard")
        .onChange(of: letters) { defaults.set(letters.rawValue, forKey: LetterMode.key) }
        .onChange(of: layout) { defaults.set(layout.rawValue, forKey: LetterLayout.key) }
    }

    private func choice<Value: Hashable & CaseIterable>(
        _ title: String, selection: Binding<Value>, name: KeyPath<Value, String>
    ) -> some View where Value.AllCases: RandomAccessCollection {
        HStack {
            Text(title).foregroundStyle(Ink.text)
            Spacer()
            Picker(title, selection: selection) {
                ForEach(Value.allCases, id: \.self) { Text($0[keyPath: name]).tag($0) }
            }
            .labelsHidden()
            .tint(Ink.secondary)
        }
        .padding(.leading, 16).padding(.trailing, 6)
        .frame(minHeight: 50)
    }
}

/// The three steps in Settings, each with a small copy of the row to look for, the one to tap outlined in honey.
struct KeyboardSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            step(1, "Tap Keyboards") {
                row(highlighted: true) {
                    Image(systemName: "keyboard").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(Color(white: 0.56), in: .rect(cornerRadius: 6))
                    Text("Keyboards")
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(white: 0.77))
                }
            }
            step(2, "Turn on SpillQuill") {
                row(highlighted: true) { Text("SpillQuill"); Spacer(); toggle }
            }
            step(3, "Turn on Allow Full Access") {
                VStack(spacing: 0) {
                    row(highlighted: false) { Text("SpillQuill"); Spacer(); toggle }
                    Color(white: 0.9).frame(height: 1).padding(.leading, 14)
                    row(highlighted: true) { Text("Allow Full Access"); Spacer(); toggle }
                }
                .background(.white, in: .rect(cornerRadius: 12))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var toggle: some View {
        Capsule().fill(Color(red: 0.2, green: 0.78, blue: 0.35)).frame(width: 46, height: 28)
            .overlay(alignment: .trailing) { Circle().fill(.white).padding(2) }
    }

    private func step(_ number: Int, _ text: String, @ViewBuilder picture: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("\(number)").font(.subheadline.weight(.bold)).foregroundStyle(Ink.background)
                    .frame(width: 28, height: 28).background(Ink.honey, in: .circle)
                Text(text).font(.body.weight(.semibold)).foregroundStyle(Ink.text)
            }
            picture()
                .font(.body).foregroundStyle(.black)
                .padding(.leading, 40)
                .accessibilityHidden(true)
        }
    }

    private func row(highlighted: Bool, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12) { content() }
            .padding(.horizontal, 14).frame(height: 48)
            .background(.white, in: .rect(cornerRadius: 12))
            .overlay {
                if highlighted { RoundedRectangle(cornerRadius: 12).strokeBorder(Ink.honey, lineWidth: 3) }
            }
    }
}

@MainActor
func openSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}

/// Like the Mac app's About window: the name, the version, who made it, and the website.
struct AboutView: View {
    private static let website = URL(string: "https://spillquill.joanfabregat.com")!
    private static let privacyPolicy = URL(string: "https://spillquill.joanfabregat.com/privacy")!

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Bottle().frame(width: 72, height: 96).padding(.bottom, 10)
                Text("SpillQuill").font(.title.bold())
                Text("Version \(Self.version)").foregroundStyle(Ink.secondary).textSelection(.enabled)
                Text("Dictation for your \(Ink.device), with the service you choose.").padding(.top, 10)
                VStack(alignment: .leading, spacing: 14) {
                    Explanation(symbol: "mic", text: "It listens only while you dictate. Your recording goes to that service and nowhere else, and is deleted once the text is written.")
                    Explanation(symbol: "key", text: "Your keys stay in your Keychain.")
                    Explanation(symbol: "keyboard", text: "The keyboard never sends or stores what you type.")
                }
                .multilineTextAlignment(.leading)
                .padding(18)
                .background(Ink.card, in: .rect(cornerRadius: 18))
                .padding(.top, 20)
                Text("© \(Self.year) Joan Fabrégat").padding(.top, 24)
                Link("spillquill.joanfabregat.com", destination: Self.website).foregroundStyle(Ink.honey)
                Link("Privacy policy", destination: Self.privacyPolicy).foregroundStyle(Ink.honey).padding(.top, 2)
                Text("Free and open source, under the MIT license.")
                    .font(.footnote).foregroundStyle(Ink.secondary).padding(.top, 10)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Ink.text)
            .padding(.horizontal, 20).padding(.vertical, 24)
        }
        .background(Ink.background)
        .navigationTitle("About SpillQuill")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }

    private static var year: String { Date.now.formatted(.dateTime.year()) }
}
