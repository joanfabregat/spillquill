import AVFAudio
import SwiftUI

/// The first launch: a service and its key, the microphone, the keyboard, and a place to try it.
struct SetupView: View {
    enum Step: Int { case welcome, service, microphone, keyboard, tryIt }

    let model: AppModel
    @State private var step = Step.welcome
    @State private var vendor = Vendor.microsoft
    @State private var form: KeyForm?
    @State private var trial = ""
    @FocusState private var trying: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if step != .welcome, step != .tryIt {
                    Button { go(Step(rawValue: step.rawValue - 1) ?? .welcome) } label: {
                        Image(systemName: "chevron.left").font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Ink.text).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Back")
                }
                Spacer()
                if step == .tryIt {
                    Button("Done") { model.finishSetup() }.font(.headline).foregroundStyle(Ink.text).padding(.horizontal, 10)
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 10)
            content.frame(maxHeight: .infinity, alignment: .top)
        }
        // On iPad the steps keep a phone-like width in the middle of the screen.
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .background(Ink.background)
        .animation(.easeInOut(duration: 0.2), value: step)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .service: service
        case .microphone: microphone
        case .keyboard: keyboard
        case .tryIt: tryIt
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                InkLine(level: 0.7, lineWidth: 2.6).frame(height: 120)
                Bottle().frame(width: 150, height: 200).offset(y: -Bottle.markDrop * 200).padding(.horizontal, 12).background(Ink.background)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 20)
            Spacer()
            title("Say it. SpillQuill writes it.", "A keyboard that turns your voice into text, in any app.", size: 38)
            Spacer()
            PrimaryButton(title: "Get started") { go(.service) }.padding(.horizontal, 22).padding(.bottom, 24)
        }
    }

    private var service: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("Who writes it down?", "You use your own key and pay the service directly.")
            List {
                Section {
                    ForEach(Vendor.byAccuracy(Vendor.online)) { option in
                        Button { choose(option) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: vendor == option ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 24))
                                    .foregroundStyle(vendor == option ? Ink.honey : Ink.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.name).font(.headline).foregroundStyle(Ink.text)
                                    Text(option.accuracyText).font(.footnote).foregroundStyle(Ink.secondary)
                                }
                                Spacer()
                                if model.services.vendors.ready.contains(option) {
                                    Label("Key saved", systemImage: "key").font(.footnote).foregroundStyle(Ink.good)
                                }
                            }
                        }
                        .inkRow()
                    }
                }
                if let form, !model.services.vendors.ready.contains(vendor) {
                    Section {
                        KeyFields(form: form).inkRow()
                    } footer: {
                        VStack(alignment: .leading, spacing: 8) {
                            if let error = form.error { Text(error).foregroundStyle(Ink.honey) }
                            if let link = form.help { Link("How do I get a key?", destination: link) }
                        }
                        .padding(.top, 6)
                    }
                }
            }
            .inkList()
            if model.services.vendors.ready.contains(vendor) {
                PrimaryButton(title: "Continue") {
                    model.services.vendors.select(vendor)
                    go(.microphone)
                }
                .padding(.horizontal, 22).padding(.bottom, 24)
            } else if let form {
                PrimaryButton(title: "Test and continue", isWorking: form.isTesting) {
                    Task { if await form.save() { go(.microphone) } }
                }
                .disabled(!form.canSave).opacity(form.canSave ? 1 : 0.5)
                .padding(.horizontal, 22).padding(.bottom, 24)
            }
        }
        .onAppear { if form == nil { choose(model.services.vendors.current ?? .microsoft) } }
    }

    private var microphone: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                InkLine(level: 0.6, lineWidth: 2.6).frame(height: 150)
                Image(systemName: "mic.fill").font(.system(size: 50)).foregroundStyle(Ink.background)
                    .frame(width: 126, height: 126).background(Ink.honey, in: .circle)
                    .padding(12).background(Ink.background, in: .circle)
            }
            .frame(maxWidth: .infinity).padding(.top, 40)
            Spacer()
            title("Let SpillQuill hear you",
                  "It listens only after you tap the microphone, and stops when you tap again. Your voice goes to \(vendor.name), and nowhere else.")
            Spacer()
            PrimaryButton(title: "Continue") {
                Task {
                    if AVAudioApplication.shared.recordPermission == .undetermined {
                        _ = await AVAudioApplication.requestRecordPermission()
                    }
                    go(.keyboard)
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 24)
        }
    }

    private var keyboard: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    title("Add the keyboard", "iOS asks you to do this part in Settings. Come back here when it’s done.")
                    KeyboardSteps().padding(.horizontal, 14)
                    Explanation(symbol: "lock", text: "Full Access lets the keyboard send your voice to the service you chose. SpillQuill never sends or stores what you type.")
                        .padding(.horizontal, 22)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 4) {
                PrimaryButton(title: "Open Settings") {
                    openSettings()
                    go(.tryIt)
                }
                SecondaryButton(title: "Do this later") { model.finishSetup() }
            }
            .padding(.horizontal, 22).padding(.bottom, 24)
        }
    }

    private var tryIt: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Try it here", "Hold the globe key and choose SpillQuill. Then tap the microphone and say something.")
            HStack(spacing: 10) {
                Image(systemName: "globe").font(.system(size: 20)).foregroundStyle(Ink.text)
                    .frame(width: 40, height: 40).background(Ink.card, in: .rect(cornerRadius: 12))
                Text("The globe is at the bottom left.").font(.subheadline).foregroundStyle(Ink.secondary)
            }
            .padding(.horizontal, 22)
            Spacer()
            TextField("", text: $trial, axis: .vertical)
                .focused($trying)
                .lineLimit(3...6)
                .foregroundStyle(Ink.text)
                .padding(14)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Ink.rest))
                .padding(.horizontal, 12).padding(.bottom, 10)
        }
        .onAppear { trying = true }
    }

    private func title(_ title: String, _ text: String, size: CGFloat = 30) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: size, weight: .bold)).foregroundStyle(Ink.text)
            Text(text).font(.body).foregroundStyle(Ink.secondary)
        }
        .padding(.horizontal, 22).padding(.vertical, 8)
    }

    private func choose(_ option: Vendor) {
        vendor = option
        form = KeyForm(services: model.services, vendor: option)
    }

    private func go(_ next: Step) { step = next }
}
