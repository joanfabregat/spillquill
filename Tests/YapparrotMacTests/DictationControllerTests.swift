import Foundation
import Testing
import YapparrotCore
@testable import YapparrotMac

@MainActor
struct DictationControllerTests {
    private final class Switches {
        var hasKey = true
        var keyError: (any Error)?
        var beeps = 0
        var alerts: [Problem] = []
    }

    private let log = EventLog()
    private let switches = Switches()
    private let microphone = FakeMicrophone()
    private let recorder = FakeRecorder()
    private let recordings = FakeRecordings()
    private let cancelKey = FakeCancelKey()
    private let processor: FakeProcessor
    private let output: FakeOutput
    private let services: DictationController.Services
    private let controller: DictationController

    init() {
        processor = FakeProcessor(recordings: recordings, log: log)
        output = FakeOutput(log: log)
        services = .init(
            hasAPIKey: { [switches] in
                if let error = switches.keyError { throw error }
                return switches.hasKey
            },
            microphone: microphone, recorder: recorder, recordings: recordings, processor: processor,
            output: output, cancelKey: cancelKey, beep: { [switches] in switches.beeps += 1 }
        )
        controller = DictationController(services: services)
        controller.onActionableProblem = { [switches] in switches.alerts.append($0) }
    }

    private func dictate(_ result: Result<String, any Error>) async {
        controller.toggle()
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        processor.finish(result)
        #expect(await eventually { controller.state == .idle })
    }

    @Test func pastesAfterTheTranscriptIsSaved() async {
        controller.toggle()
        #expect(controller.state == .recording)
        #expect(cancelKey.isArmed)

        controller.toggle()
        #expect(controller.state == .transcribing)
        #expect(!cancelKey.isArmed)
        #expect(!recorder.isRecording)
        #expect(await eventually { processor.isWaiting })
        #expect(output.pasted.isEmpty)

        processor.finish(.success("Hello"))
        #expect(await eventually { controller.state == .idle })
        #expect(output.pasted == ["Hello"])
        #expect(log.events == ["saved", "pasted"])
        #expect(controller.problem == nil)
    }

    @Test func ignoresVeryShortRecordings() {
        recorder.length = 0.39
        controller.toggle()
        controller.toggle()
        #expect(controller.state == .idle)
        #expect(recordings.discarded == recordings.created)
        #expect(controller.problem == nil)
    }

    @Test func escapeDiscardsTheRecording() {
        controller.toggle()
        cancelKey.action?()
        #expect(controller.state == .idle)
        #expect(!recorder.isRecording)
        #expect(!cancelKey.isArmed)
        #expect(recordings.discarded == recordings.created)
        #expect(recordings.pending.isEmpty)
    }

    @Test func cancelDoesNothingOutsideARecording() async {
        controller.cancel()
        #expect(recordings.discarded.isEmpty)
        controller.toggle()
        controller.toggle()
        controller.cancel()
        #expect(controller.state == .transcribing)
        #expect(recordings.discarded.isEmpty)
    }

    @Test func failureKeepsTheAudioAndTheError() async {
        await dictate(.failure(FakeError()))
        #expect(controller.problem?.message == "It went wrong.")
        #expect(recordings.pending == recordings.created)
        #expect(output.pasted.isEmpty)
        #expect(switches.alerts.isEmpty)

        controller.toggle()
        #expect(controller.problem == nil)
    }

    @Test func rejectedKeyPointsToTheSettings() async {
        await dictate(.failure(TranscriptionError.invalidAPIKey))
        #expect(switches.alerts.map(\.remedy) == [.openAISettings])
        controller.clearProblem(fixedBy: .openAISettings)
        #expect(controller.problem == nil)
    }

    @Test func pressWhileTranscribingOnlyBeeps() async {
        controller.toggle()
        controller.toggle()
        controller.toggle()
        #expect(controller.state == .transcribing)
        #expect(switches.beeps == 1)
        #expect(recordings.created.count == 1)
        #expect(await eventually { processor.isWaiting })
        processor.finish(.success("Hello"))
        #expect(await eventually { output.pasted == ["Hello"] })
    }

    @Test func missingKeyIsReportedBeforeRecording() {
        switches.hasKey = false
        controller.toggle()
        #expect(controller.state == .idle)
        #expect(recordings.created.isEmpty)
        #expect(switches.alerts == [.missingKey])
    }

    @Test func unreadableKeyIsReportedBeforeRecording() {
        switches.keyError = FakeError()
        controller.toggle()
        #expect(recordings.created.isEmpty)
        #expect(controller.problem?.message == "It went wrong.")
    }

    @Test func startsOnceTheMicrophoneIsAllowed() async {
        microphone.status = .undecided
        controller.toggle()
        #expect(controller.state == .askingPermission)
        #expect(await eventually { microphone.isAsking })
        microphone.reply(true)
        #expect(await eventually { controller.state == .recording })
    }

    @Test func secondPressDuringTheQuestionMeansDoNotRecord() async {
        microphone.status = .undecided
        controller.toggle()
        #expect(await eventually { microphone.isAsking })
        controller.toggle()
        #expect(microphone.requests == 1)
        microphone.reply(true)
        #expect(await eventually { controller.state == .idle })
        #expect(recorder.starts == 0)
    }

    @Test func deniedMicrophoneIsExplained() async {
        microphone.status = .undecided
        controller.toggle()
        #expect(await eventually { microphone.isAsking })
        microphone.reply(false)
        #expect(await eventually { switches.alerts == [.microphoneDenied] })
        controller.toggle()
        #expect(switches.alerts.count == 2)
        #expect(recordings.created.isEmpty)
    }

    @Test func failedStartDeletesTheFile() {
        recorder.startError = RecorderError.noInputDevice
        controller.toggle()
        #expect(controller.state == .idle)
        #expect(!cancelKey.isArmed)
        #expect(recordings.discarded == recordings.created)
        #expect(controller.problem?.message == RecorderError.noInputDevice.errorDescription)
    }

    @Test func keepsWhatWasRecordedWhenTheRecorderStops() async {
        controller.toggle()
        recorder.onUnexpectedStop?()
        #expect(controller.state == .transcribing)
        #expect(await eventually { processor.isWaiting })
        processor.finish(.success("Half"))
        #expect(await eventually { controller.state == .idle })
        #expect(output.pasted == ["Half"])
        #expect(controller.problem == .stoppedEarly)
    }

    @Test func saysSoWhenTheRecorderStopsWithNothing() {
        recorder.length = 0
        controller.toggle()
        recorder.onUnexpectedStop?()
        #expect(controller.state == .idle)
        #expect(controller.problem == .nothingRecorded)
        #expect(recordings.discarded == recordings.created)
    }

    @Test func stopsAtTheMaximumLength() async {
        let controller = DictationController(services: services, maximumLength: .milliseconds(20))
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        #expect(controller.state == .transcribing)
        processor.finish(.success("Long"))
        #expect(await eventually { output.pasted == ["Long"] })
    }

    @Test func cancelledRecordingDoesNotEndTheNextOne() async throws {
        let controller = DictationController(services: services, maximumLength: .milliseconds(200))
        controller.toggle()
        controller.cancel()
        try await Task.sleep(for: .milliseconds(150))
        controller.toggle()
        try await Task.sleep(for: .milliseconds(100))
        #expect(controller.state == .recording)
    }

    @Test func missingAccessibilityIsExplained() async {
        output.outcome = .needsAccessibility
        await dictate(.success("Hello"))
        #expect(switches.alerts == [.accessibilityMissing])
    }

    @Test func quitWhileRecordingKeepsTheAudio() {
        controller.toggle()
        controller.prepareToQuit()
        #expect(!recorder.isRecording)
        #expect(recordings.pending == recordings.created)
        controller.prepareToQuit()
        #expect(recordings.pending.count == 1)
    }

    @Test func quitWhileTranscribingKeepsTheAudio() {
        controller.toggle()
        controller.toggle()
        controller.prepareToQuit()
        #expect(recordings.pending == recordings.created)
    }

    @Test func quitWhenIdleKeepsNothing() async {
        await dictate(.success("Hello"))
        controller.prepareToQuit()
        #expect(recordings.pending.isEmpty)
    }

    @Test func sleepStopsTheRecordingAndKeepsIt() {
        controller.toggle()
        controller.macWillSleep()
        #expect(controller.state == .idle)
        #expect(recordings.pending == recordings.created)
        #expect(controller.problem == .macWentToSleep)
    }

    @Test func retryCopiesInsteadOfPasting() async {
        let older = Recording(url: URL(filePath: "/dev/null"))
        let newer = Recording(url: URL(filePath: "/dev/null"))
        recordings.pending = [newer, older]
        controller.retry()
        controller.retry()
        #expect(await eventually { processor.isWaiting })
        #expect(processor.processed == [newer])
        processor.finish(.success("Again"))
        #expect(await eventually { controller.state == .idle })
        #expect(output.copied == ["Again"])
        #expect(output.pasted.isEmpty)
        #expect(controller.notice != nil)
        #expect(recordings.pending == [older])
    }
}
