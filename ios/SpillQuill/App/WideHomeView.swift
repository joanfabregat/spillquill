import SwiftUI

/// The iPad's window, laid out as the Mac's: this week's card, the texts, the microphone at the bottom, and
/// Statistics in a side panel. A tapped text shows its actions under it instead of opening a page.
struct WideHomeView: View {
    @Bindable var model: AppModel
    @AppStorage("statisticsPanel") private var showsStatistics = true
    /// Narrow windows slide Statistics over the texts, only when asked for.
    @State private var showsStatisticsSheet = false
    private let slide = Animation.spring(duration: 0.35, bounce: 0)
    @State private var fits = true
    @State private var bottomInset: CGFloat = 0
    @State private var showsSettings = false
    @State private var settingsPath: [Route] = []

    var body: some View {
        GeometryReader { window in
            // Beside the panel the texts need room, so a narrow window (portrait, Split View) opens it over them.
            let wide = window.size.width >= 1000
            VStack(spacing: 0) {
                header
                Ink.line.frame(height: 1)
                // Wide, the panel slides in beside the texts and pushes them. Narrow, it slides in over them.
                HStack(spacing: 0) {
                    main
                    if showsStatistics && wide {
                        panel.transition(.move(edge: .trailing))
                    }
                }
                .animation(slide, value: showsStatistics)
                .clipped()
                .overlay {
                    if showsStatisticsSheet && !wide {
                        Color.black.opacity(0.35)
                            .onTapGesture { withAnimation(slide) { showsStatisticsSheet = false } }
                            .accessibilityLabel("Close Statistics")
                            .accessibilityAddTraits(.isButton)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .trailing) {
                    if showsStatisticsSheet && !wide {
                        panel
                            .shadow(color: .black.opacity(0.4), radius: 24)
                            .transition(.move(edge: .trailing))
                    }
                }
                .clipped()
            }
            // The panel and the dimming reach the bottom edge; the microphone bar keeps clear of the home indicator.
            .ignoresSafeArea(.container, edges: .bottom)
            .background(Ink.background)
            .onChange(of: wide, initial: true) { _, wide in
                fits = wide
                showsStatisticsSheet = false
            }
            .onChange(of: window.safeAreaInsets.bottom, initial: true) { _, inset in bottomInset = inset }
        }
        .sheet(isPresented: $showsSettings) {
            NavigationStack(path: $settingsPath) {
                SettingsView(model: model)
                    .navigationTitle("Settings")
                    .toolbar { Button("Done") { showsSettings = false }.fontWeight(.semibold) }
                    .navigationDestination(for: Route.self) { RouteView(model: model, route: $0) }
            }
            .tint(Ink.honey)
        }
        .onChange(of: model.justAdded?.index) { model.justAdded = nil }
        .onChange(of: model.settingsRequest) { _, pages in
            guard let pages else { return }
            model.settingsRequest = nil
            settingsPath = pages
            showsSettings = true
        }
    }

    // MARK: Toolbar

    private var header: some View {
        HStack(spacing: 6) {
            Bottle().frame(width: 20, height: 28)
            Text("SpillQuill").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.text)
                .padding(.leading, 4)
            Spacer()
            toolButton("chart.bar.xaxis", "Statistics", on: fits ? showsStatistics : showsStatisticsSheet) {
                withAnimation(slide) { if fits { showsStatistics.toggle() } else { showsStatisticsSheet.toggle() } }
            }
            toolButton("gearshape", "Settings") { showsSettings = true }
        }
        .padding(.leading, 22).padding(.trailing, 14)
        .frame(height: 60)
    }

    private func toolButton(_ symbol: String, _ label: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(on ? Ink.honey : Ink.text)
                .frame(width: 44, height: 40)
                .background(on ? Ink.card : .clear, in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Texts

    private var main: some View {
        VStack(spacing: 0) {
            let days = Day.group(model.services.history.transcripts)
            if model.services.history.transcripts.isEmpty {
                VStack(spacing: 10) {
                    Text("Nothing yet").font(.title2.weight(.semibold)).foregroundStyle(Ink.text)
                    Text("Tap the microphone and say something. What you dictate here or with the keyboard appears here.")
                        .foregroundStyle(Ink.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scroller in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            WeekCard(usage: model.services.usage, showsLink: !(fits && showsStatistics)) {
                                withAnimation(slide) { if fits { showsStatistics = true } else { showsStatisticsSheet = true } }
                            }
                            ForEach(days, id: \.title) { day in
                                Text(day.title.uppercased())
                                    .font(.subheadline.weight(.semibold)).tracking(0.8).foregroundStyle(Ink.secondary)
                                    .padding(.top, 10).padding(.leading, 6)
                                ForEach(day.transcripts) { transcript in
                                    WideCard(model: model, transcript: transcript).id(transcript.id)
                                }
                            }
                        }
                        .padding(.horizontal, 26).padding(.top, 20).padding(.bottom, 36)
                    }
                    .onChange(of: model.selected) { _, id in
                        if let id { withAnimation { scroller.scrollTo(id) } }
                    }
                    // The texts fade into the microphone bar instead of stopping at a hard edge, as on the Mac.
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [Ink.background.opacity(0), Ink.background], startPoint: .top, endPoint: .bottom)
                            .frame(height: 44)
                            .allowsHitTesting(false)
                    }
                }
            }
            dock
        }
        .frame(maxWidth: .infinity)
    }

    /// Statistics, beside the texts or over them, with a line on its edge.
    private var panel: some View {
        HStack(spacing: 0) {
            Ink.line.frame(width: 1)
            StatisticsView(model: model, inPanel: true)
        }
        .frame(width: 381)
    }

    private var dock: some View {
        HStack(spacing: 16) {
            Text("Tap to dictate here").frame(maxWidth: .infinity, alignment: .leading)
            Button { model.record() } label: {
                RecordButtonFace(diameter: 80).shadow(color: Ink.honey.opacity(0.35), radius: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start dictating")
            Text("Anywhere else: the SpillQuill keyboard").frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.subheadline).foregroundStyle(Ink.secondary)
        .padding(.horizontal, 34).padding(.top, 12).padding(.bottom, 20 + bottomInset)
    }
}

/// This week's words, minutes saved and minutes spoken, as on the Mac. Hidden until the first dictation.
private struct WeekCard: View {
    let usage: UsageStore
    let showsLink: Bool
    let open: () -> Void

    var body: some View {
        if !usage.entries.isEmpty {
            let report = UsageReport(usage.entries, period: .week)
            HStack(alignment: .firstTextBaseline, spacing: 36) {
                number("\(report.words.formatted()) words", "this week", big: true)
                number(UsageReport.duration(report.secondsSaved), "saved")
                number(UsageReport.duration(report.seconds), "speaking")
                Spacer(minLength: 0)
                if showsLink {
                    Button(action: open) {
                        HStack(spacing: 18) {
                            Sparkline(bars: report.bars)
                            Text("Statistics \(Image(systemName: "chevron.right"))")
                                .font(.subheadline).foregroundStyle(Ink.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] }
                }
            }
            .padding(.horizontal, 22).padding(.vertical, 16)
            .background(Ink.card, in: .rect(cornerRadius: 18))
        }
    }

    private func number(_ value: String, _ label: String, big: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(big ? .title.weight(.bold) : .title3.weight(.semibold)).foregroundStyle(Ink.text)
            Text(label).font(.subheadline).foregroundStyle(Ink.secondary)
        }
    }
}

/// One text in the iPad's list. Tapping it selects it and shows Copy, Share, Add more and Delete under it.
private struct WideCard: View {
    let model: AppModel
    let transcript: Transcript
    @State private var copied = false
    @State private var confirmsDelete = false

    private var isSelected: Bool { model.selected == transcript.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(transcript.text)
                .font(Ink.words(21)).foregroundStyle(Ink.text)
                .lineSpacing(4)
                .lineLimit(isSelected ? nil : 5)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(meta).font(.subheadline).foregroundStyle(Ink.secondary)
            if isSelected { actions }
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .background(Ink.card, in: .rect(cornerRadius: 18))
        .overlay { if isSelected { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.honey, lineWidth: 2) } }
        .contentShape(.rect)
        .onTapGesture {
            withAnimation(.snappy) { model.selected = isSelected ? nil : transcript.id }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
        .onChange(of: transcript.text) { copied = false }
        .confirmationDialog("Delete this text?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) { withAnimation { model.delete(transcript.id) } }
        }
    }

    private var meta: String {
        let time = transcript.createdAt.formatted(.dateTime.hour().minute())
        let words = transcript.text.split(whereSeparator: \.isWhitespace).count
        let place = transcript.device == .watch ? " · Apple Watch" : ""
        return "\(time)\(place) · \(words) \(words == 1 ? "word" : "words")"
    }

    private var actions: some View {
        VStack(spacing: 14) {
            Ink.line.frame(height: 1)
            HStack(spacing: 10) {
                pill(copied ? "Copied" : "Copy", copied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = transcript.text
                    copied = true
                }
                ShareLink(item: transcript.text) { pillLabel("Share", "square.and.arrow.up") }
                    .buttonStyle(.plain)
                Button { model.record(addingTo: transcript) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "mic.fill")
                        Text("Add more")
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.background)
                    .padding(.horizontal, 16).frame(height: 38)
                    .background(Ink.honey, in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add more to this text")
                Spacer()
                pill("Delete", "trash") { confirmsDelete = true }
            }
        }
        .padding(.top, 8)
    }

    private func pill(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { pillLabel(title, symbol) }.buttonStyle(.plain)
    }

    private func pillLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
            Text(title)
        }
        .font(.subheadline.weight(.medium)).foregroundStyle(Ink.text)
        .padding(.horizontal, 16).frame(height: 38)
        .background(Ink.rest.opacity(0.55), in: .capsule)
    }
}
