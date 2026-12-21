import SwiftUI

/// Full screen while you speak, then while the text is written.
struct RecordingView: View {
    let model: AppModel

    var body: some View {
        let dictation = model.dictation
        VStack(spacing: 0) {
            HStack {
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 20)).foregroundStyle(Ink.text)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(dictation.problem == nil ? "Cancel" : "Close")
                Spacer()
            }
            .padding(.horizontal, 12)
            Spacer()
            if let problem = dictation.problem {
                VStack(spacing: 18) {
                    Image(systemName: problem.isOffline ? "wifi.slash" : "exclamationmark.circle")
                        .font(.system(size: 40)).foregroundStyle(Ink.honey)
                    Text(problem.needsEngine ? "Choose a dictation engine and paste your key in Settings." : problem.message)
                        .font(.title3).foregroundStyle(Ink.text).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 32)
                Spacer()
                VStack(spacing: 4) {
                    if problem.needsEngine {
                        PrimaryButton(title: "Open Settings") { model.openEngineSettings() }
                        SecondaryButton(title: "Not now") { close() }
                    } else if problem.canRetry {
                        PrimaryButton(title: "Try again") { dictation.retry() }
                        SecondaryButton(title: "Discard the recording") { close() }
                    } else {
                        PrimaryButton(title: "Close") { close() }
                    }
                }
                .padding(.horizontal, 22).padding(.bottom, 24)
            } else {
                Text(Duration.seconds(dictation.seconds).formatted(.time(pattern: .minuteSecond)))
                    .font(.system(size: 60, weight: .light).monospacedDigit())
                    .foregroundStyle(Ink.text)
                InkLine(level: dictation.phase == .recording ? max(dictation.level, 0.15) : nil, lineWidth: 2.6)
                    .frame(height: 150)
                    .padding(.vertical, 40)
                Spacer()
                control(dictation)
                    .padding(.bottom, 40)
            }
        }
        .background(Ink.background)
    }

    @ViewBuilder private func control(_ dictation: Dictation) -> some View {
        VStack(spacing: 12) {
            if dictation.phase == .transcribing {
                Bottle(mark: .dots).frame(width: 66, height: 88)
                Text("Writing it down").font(.subheadline).foregroundStyle(Ink.secondary)
            } else {
                Button { dictation.stop() } label: {
                    RoundedRectangle(cornerRadius: 7).fill(.white).frame(width: 30, height: 30)
                        .frame(width: 88, height: 88)
                        .background(Ink.stop, in: .circle)
                }
                .buttonStyle(.plain)
                .disabled(dictation.phase != .recording)
                .accessibilityLabel("Stop")
                Text("Tap to stop").font(.subheadline).foregroundStyle(Ink.secondary)
            }
        }
        .frame(height: 130)
    }

    private func close() {
        model.dictation.cancel()
        model.dictation.dismissProblem()
        model.isRecording = false
    }
}
