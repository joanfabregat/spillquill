import SwiftUI

/// The iPhone's home, or the iPad's wide window when there is room for it.
struct HomeView: View {
    @Bindable var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if sizeClass == .regular {
                WideHomeView(model: model)
            } else {
                PhoneHomeView(model: model)
            }
        }
        .onChange(of: sizeClass, initial: true) { _, size in model.isWide = size == .regular }
        .fullScreenCover(isPresented: $model.isRecording) { RecordingView(model: model) }
        .fullScreenCover(isPresented: $model.isSettingUp) { SetupView(model: model) }
    }
}

/// The page each route opens, the same on iPhone and iPad.
struct RouteView: View {
    let model: AppModel
    let route: Route

    var body: some View {
        switch route {
        case .transcript(let id):
            if let transcript = model.transcript(id) { TranscriptView(model: model, transcript: transcript) }
        case .settings: SettingsView(model: model)
        case .service: ServiceView(model: model)
        case .languages: LanguagesView(settings: model.services.settings)
        case .dictionary: DictionaryView(settings: model.services.settings)
        case .replacements: ReplacementsView(settings: model.services.settings)
        case .sync: SyncView(sync: model.sync, keySync: model.keySync, cloud: model.cloud, services: model.services)
        case .keyboard: KeyboardSetupView(defaults: model.services.defaults)
        case .privacy: PrivacyView(model: model)
        case .about: AboutView()
        case .statistics: StatisticsView(model: model)
        }
    }
}

/// Texts grouped by day, newest first.
struct Day {
    let title: String
    let transcripts: [Transcript]

    static func group(_ transcripts: [Transcript]) -> [Day] {
        let calendar = Calendar.current
        var days: [Day] = []
        for transcript in transcripts {
            let date = transcript.createdAt
            let title = calendar.isDateInToday(date) ? "Today"
                : calendar.isDateInYesterday(date) ? "Yesterday"
                : date.formatted(.dateTime.weekday(.wide).day().month(.wide))
            if days.last?.title == title {
                days[days.count - 1] = Day(title: title, transcripts: days[days.count - 1].transcripts + [transcript])
            } else {
                days.append(Day(title: title, transcripts: [transcript]))
            }
        }
        return days
    }
}

private struct PhoneHomeView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack(path: $model.path) {
            VStack(spacing: 0) {
                header
                texts
                dock
            }
            .background(Ink.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { RouteView(model: model, route: $0) }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Bottle().frame(width: 24, height: 32)
            Text("SpillQuill").font(.system(size: 26, weight: .bold)).foregroundStyle(Ink.text)
            Spacer()
            NavigationLink(value: Route.settings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 20)).foregroundStyle(Ink.text)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Settings")
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var texts: some View {
        let days = Day.group(model.services.history.transcripts)
        if days.isEmpty {
            VStack(spacing: 10) {
                Text("Nothing yet").font(.title3.weight(.semibold)).foregroundStyle(Ink.text)
                Text("Tap the microphone and say something. What you dictate here or with the keyboard appears here.")
                    .font(.body).foregroundStyle(Ink.secondary).multilineTextAlignment(.center)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    WeekStrip(usage: model.services.usage)
                    ForEach(days, id: \.title) { day in
                        Text(day.title)
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.secondary)
                            .padding(.top, 12).padding(.leading, 4)
                        ForEach(day.transcripts) { TextCard(transcript: $0) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
    }

    private var dock: some View {
        ZStack {
            InkLine(level: nil).frame(height: 100)
            Button { model.record() } label: {
                RecordButtonFace(diameter: 76)
                    .padding(.horizontal, 14)
                    .background(Ink.background)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start dictating")
        }
        .frame(height: 120)
    }
}

private struct TextCard: View {
    let transcript: Transcript
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            NavigationLink(value: Route.transcript(transcript.id)) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(transcript.text)
                        .font(Ink.words(18)).foregroundStyle(Ink.text)
                        .lineLimit(4).multilineTextAlignment(.leading)
                    HStack(spacing: 4) {
                        if transcript.device == .watch {
                            Image(systemName: "applewatch").accessibilityLabel("From Apple Watch")
                        }
                        Text(transcript.createdAt, format: .dateTime.hour().minute())
                    }
                    .font(.footnote).foregroundStyle(Ink.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button {
                UIPasteboard.general.string = transcript.text
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 17)).foregroundStyle(copied ? Ink.honey : Ink.secondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copied ? "Copied" : "Copy")
            .sensoryFeedback(.success, trigger: copied) { _, new in new }
        }
        .padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 10)
        .background(Ink.card, in: .rect(cornerRadius: 18))
    }
}
