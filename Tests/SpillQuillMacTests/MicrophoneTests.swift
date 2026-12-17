import AVFoundation
import Foundation
import Testing
@testable import SpillQuillMac

@MainActor
struct MicrophoneTests {
    private let storage = TemporaryDefaults()
    private let microphones = FakeMicrophones()

    private func makeChoice() -> MicrophoneChoice {
        MicrophoneChoice(defaults: storage.defaults, microphones: microphones)
    }

    @Test func followsTheMacUntilOneIsSelected() {
        let choice = makeChoice()
        #expect(choice.inUse == FakeMicrophones.desk)
        #expect(choice.connectedSelection == nil)
        microphones.systemDefault = FakeMicrophones.headset
        #expect(choice.inUse == FakeMicrophones.headset)
    }

    @Test func remembersTheSelection() {
        makeChoice().select(FakeMicrophones.headset)
        #expect(makeChoice().inUse == FakeMicrophones.headset)
        makeChoice().select(nil)
        #expect(makeChoice().selected == nil)
    }

    @Test func usesTheDefaultWhileTheSelectionIsUnplugged() {
        let choice = makeChoice()
        choice.select(FakeMicrophones.headset)
        microphones.connected = [FakeMicrophones.desk]
        #expect(choice.inUse == FakeMicrophones.desk)
        microphones.connected.append(FakeMicrophones.headset)
        #expect(choice.inUse == FakeMicrophones.headset)
    }

    /// Prepares a real microphone without turning it on, then feeds it a tone on another thread, as macOS would.
    @Test(.enabled(if: AVCaptureDevice.default(for: .audio) != nil))
    func writesWhatTheMicrophoneSends() async throws {
        let microphone = try #require(SystemMicrophones().systemDefault)
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let recording = try MicrophoneRecording(
            url: url, settings: AudioRecorder.format, microphoneID: microphone.id
        )
        #expect(recording.isRecording)
        #expect(recording.currentTime == 0)

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Thread {
                for buffer in 0..<40 {
                    let samples = (0..<1200).map { 0.5 * sin(Float(buffer * 1200 + $0) * 2 * .pi * 440 / 24_000) }
                    samples.withUnsafeBufferPointer { recording.write($0) }
                }
                continuation.resume()
            }.start()
        }
        #expect(abs(recording.currentTime - 2) < 0.001)
        // A sine wave at half the maximum.
        #expect(abs(recording.averagePower + 9) < 0.5)

        recording.stop()
        #expect(abs(AudioRecorder.length(of: url) - 2) < 0.2)
    }
}
