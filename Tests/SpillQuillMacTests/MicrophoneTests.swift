import AVFoundation
import Foundation
import SpillQuillCore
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

    @Test func warnsAboutBluetooth() {
        let airPods = Microphone(id: "airpods", name: "Joan’s AirPods Pro")
        let choice = makeChoice()
        microphones.connected.append(airPods)
        microphones.bluetooth = ["headset", "airpods"]
        microphones.builtIn = FakeMicrophones.desk
        #expect(choice.bluetoothWarning == nil)

        // Also if it is only the default of the Mac.
        microphones.systemDefault = airPods
        #expect(choice.bluetoothWarning == BluetoothWarning(isAirPods: true, builtIn: FakeMicrophones.desk))
        choice.select(FakeMicrophones.headset)
        #expect(choice.bluetoothWarning?.isAirPods == false)
        microphones.builtIn = nil
        #expect(choice.bluetoothWarning?.text.contains("with a cable") == true)
        choice.select(FakeMicrophones.desk)
        #expect(choice.bluetoothWarning == nil)
    }

    @Test func checkFollowsTheChoice() {
        let choice = makeChoice()
        var opened: [(id: String, level: FakeLevel)] = []
        let check = MicrophoneCheck(choice: choice) { microphone in
            opened.append((microphone.id, FakeLevel()))
            return opened.last!.level
        }
        check.update(looksForChanges: true)
        check.update(looksForChanges: true)
        #expect(opened.map(\.id) == ["desk"])
        #expect(check.level == 1)

        choice.select(FakeMicrophones.headset)
        check.update(looksForChanges: false)
        #expect(opened.map(\.id) == ["desk", "headset"])
        #expect(opened[0].level.isStopped)

        microphones.connected = [FakeMicrophones.desk]
        check.update(looksForChanges: true)
        #expect(opened.map(\.id) == ["desk", "headset", "desk"])
        check.stop()
        let areStopped = opened.allSatisfy { $0.level.isStopped }
        #expect(areStopped)
        #expect(check.level == 0)
    }

    /// Once per microphone, instead of ten times a second.
    @Test func checkDoesNotRetryAMicrophoneThatFails() {
        var attempts = 0
        let check = MicrophoneCheck(choice: makeChoice()) { _ in
            attempts += 1
            throw RecorderError.couldNotStart
        }
        check.update(looksForChanges: true)
        check.update(looksForChanges: true)
        #expect(attempts == 1)
        #expect(check.errorMessage == RecorderError.couldNotStart.errorDescription)
    }

    /// For the check in the setup window, which keeps nothing.
    @Test(.enabled(if: AVCaptureDevice.default(for: .audio) != nil))
    func measuresWithoutAFile() throws {
        let microphone = try #require(SystemMicrophones().systemDefault)
        let recording = try MicrophoneRecording(url: nil, microphoneID: microphone.id)
        [Float](repeating: 0.1, count: 1_200).withUnsafeBufferPointer { recording.write($0) }
        #expect(abs(recording.averagePower + 20) < 0.5)
        recording.stop()
    }

    /// Prepares a real microphone without turning it on, then feeds it a tone on another thread, as macOS would.
    @Test(.enabled(if: AVCaptureDevice.default(for: .audio) != nil), arguments: RecordingFormat.allCases)
    func writesWhatTheMicrophoneSends(_ format: RecordingFormat) async throws {
        let microphone = try #require(SystemMicrophones().systemDefault)
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(format.rawValue)")
        defer { try? FileManager.default.removeItem(at: url) }
        let recording = try MicrophoneRecording(url: url, microphoneID: microphone.id)
        let rate = format == .m4a ? 24_000 : 16_000
        #expect(recording.isRecording)
        #expect(recording.currentTime == 0)

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Thread {
                for buffer in 0..<40 {
                    let count = rate / 20
                    let samples = (0..<count).map {
                        0.5 * sin(Float(buffer * count + $0) * 2 * .pi * 440 / Float(rate))
                    }
                    samples.withUnsafeBufferPointer { recording.write($0) }
                }
                continuation.resume()
            }.start()
        }
        #expect(abs(recording.currentTime - 2) < 0.001)
        // A sine wave at half the maximum.
        #expect(abs(recording.averagePower + 9) < 0.5)

        recording.stop()
        #expect(abs(RecordingFile.length(of: url) - 2) < 0.1)
    }
}
