import SwiftUI

@main
struct SpillQuillWatchApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            WatchRoot(model: model)
                .tint(Ink.honey)
                .onChange(of: phase) { _, phase in if phase == .active { model.sendWaiting() } }
        }
    }
}

/// One screen at a time: the button and the texts, recording, writing, a new text, or a problem.
struct WatchRoot: View {
    let model: WatchModel

    var body: some View {
        Group {
            switch model.phase {
            case .recording: RecordingScreen(model: model)
            case .writing: WritingScreen(engine: model.engine)
            case .idle:
                if let problem = model.problem {
                    ProblemScreen(model: model, problem: problem)
                } else if let shown = model.shown {
                    NavigationStack {
                        TextScreen(transcript: shown) { model.shown = nil }
                            .navigationTitle("SpillQuill")
                            .containerBackground(Ink.background, for: .navigation)
                    }
                } else {
                    HomeScreen(model: model)
                }
            }
        }
        .animation(.snappy, value: model.phase)
    }
}

/// The honey button, what waits, and the last texts below it.
struct HomeScreen: View {
    let model: WatchModel
    @State private var asksAboutWaiting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    Button { model.record() } label: { RecordButtonFace(diameter: 92) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dictate")
                        .padding(.top, 4)
                    Text("Tap to dictate").font(.footnote).foregroundStyle(Ink.secondary)
                    if model.waiting > 0 {
                        Button { asksAboutWaiting = true } label: {
                            HStack(spacing: 6) {
                                Circle().fill(Ink.honey).frame(width: 6, height: 6)
                                Text("\(model.waiting) waiting for a connection").font(.caption2)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Ink.card, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                        .confirmationDialog(
                            model.waiting == 1 ? "1 recording waits" : "\(model.waiting) recordings wait",
                            isPresented: $asksAboutWaiting, titleVisibility: .visible
                        ) {
                            Button("Try now") { model.sendWaiting() }
                            Button("Discard", role: .destructive) { model.discardWaiting() }
                        } message: {
                            Text(model.waiting == 1
                                ? "It’s written down when the Watch is online again, and deleted a day after you recorded it."
                                : "They’re written down when the Watch is online again, and deleted a day after you recorded them.")
                        }
                    }
                    ForEach(model.history.transcripts) { transcript in
                        NavigationLink {
                            TextScreen(transcript: transcript, done: nil)
                                .containerBackground(Ink.background, for: .navigation)
                        } label: {
                            TextRow(transcript: transcript)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            }
            .navigationTitle("SpillQuill")
            .containerBackground(Ink.background, for: .navigation)
        }
    }
}

struct TextRow: View {
    let transcript: Transcript

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(.system(size: 11)).foregroundStyle(Ink.secondary)
            Text(transcript.text).font(.system(size: 15)).foregroundStyle(Ink.text).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Ink.card, in: .rect(cornerRadius: 14))
    }

    private var caption: String {
        let time = transcript.createdAt.formatted(.dateTime.hour().minute())
        let calendar = Calendar.current
        if calendar.isDateInToday(transcript.createdAt) { return "Today · \(time)" }
        if calendar.isDateInYesterday(transcript.createdAt) { return "Yesterday · \(time)" }
        return transcript.createdAt.formatted(.dateTime.day().month()) + " · \(time)"
    }
}

struct RecordingScreen: View {
    let model: WatchModel

    var body: some View {
        VStack(spacing: 6) {
            Text(Duration.seconds(model.seconds).formatted(.time(pattern: .minuteSecond)))
                .font(.system(size: 40, weight: .light).monospacedDigit())
                .foregroundStyle(Ink.text)
            InkLine(level: max(model.level, 0.15), lineWidth: 2.2)
                .frame(height: 40)
            Button { model.stop() } label: {
                RoundedRectangle(cornerRadius: 5).fill(.white).frame(width: 20, height: 20)
                    .frame(width: 58, height: 58)
                    .background(Ink.stop, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop")
            Text("Tap to stop").font(.footnote).foregroundStyle(Ink.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.background)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", systemImage: "xmark") { model.cancel() }
            }
        }
    }
}

struct WritingScreen: View {
    let engine: Vendor?

    var body: some View {
        VStack(spacing: 4) {
            Bottle(mark: .dots).frame(width: 52, height: 70).padding(.bottom, 8)
            Text("Writing it down").font(.headline).foregroundStyle(Ink.text)
            if let engine {
                Text("with \(engine.name)").font(.footnote).foregroundStyle(Ink.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.background)
    }
}

/// A text, in the system font: easier to read on the small screen than the iPhone's serif.
struct TextScreen: View {
    let transcript: Transcript
    /// Shown for a new text; the list's texts go back with the arrow.
    let done: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(transcript.text).font(.system(size: 17)).foregroundStyle(Ink.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    ShareLink(item: transcript.text) {
                        Text("Share").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.background)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Ink.honey, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    if let done {
                        Button(action: done) {
                            Text("Done").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.text)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(Ink.card, in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

struct ProblemScreen: View {
    let model: WatchModel
    let problem: WatchModel.Problem

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 30)).foregroundStyle(Ink.honey).padding(.top, 6)
                Text(title).font(.headline).foregroundStyle(Ink.text).multilineTextAlignment(.center)
                Text(message).font(.footnote).foregroundStyle(Ink.secondary).multilineTextAlignment(.center)
                if case .failed = problem, model.hasFailed {
                    wide("Try again", primary: true) { model.retry() }.padding(.top, 6)
                    wide("Discard", primary: false) { model.discardFailed() }
                } else {
                    wide("OK", primary: false) { model.problem = nil }.padding(.top, 6)
                }
            }
        }
        .background(Ink.background)
    }

    private func wide(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(primary ? Ink.background : Ink.text)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(primary ? Ink.honey : Ink.card, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private var symbol: String {
        switch problem {
        case .notSetUp: "iphone"
        case .offline: "wifi.slash"
        case .microphone: "mic.slash"
        case .failed: "exclamationmark.circle"
        }
    }

    private var title: String {
        switch problem {
        case .notSetUp: "Set up on your iPhone"
        case .offline: "No connection"
        case .microphone: "Microphone off"
        case .failed: "Not written down"
        }
    }

    private var message: String {
        switch problem {
        case .notSetUp: "Choose an online engine and add its key in the SpillQuill app. The Watch picks it up from there."
        case .offline: "Your recording is kept for a day. It’s written down when the Watch is online again."
        case .microphone: "Allow SpillQuill to use the microphone in the Watch’s Settings, Privacy & Security, Microphone."
        case .failed(let reason): reason
        }
    }
}
