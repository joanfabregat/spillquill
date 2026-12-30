import Foundation
import Testing
import SpillQuillCore
@testable import SpillQuillMac

@MainActor
struct DictationControllerTests {
    private final class Switches {
        var hasVendor = true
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
            recordingFormat: { [switches] in switches.hasVendor ? .m4a : nil },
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
        #expect(cancelKey.isArmed)
        #expect(!recorder.isRecording)
        #expect(await eventually { processor.isWaiting })
        #expect(output.pasted.isEmpty)

        processor.finish(.success("Hello"))
        #expect(await eventually { controller.state == .idle })
        #expect(!cancelKey.isArmed)
        #expect(output.pasted == ["Hello"])
        #expect(log.events == ["saved", "pasted"])
        #expect(controller.problem == nil)
    }

    private func dictateUntilCorrecting() async {
        processor.corrects = true
        controller.toggle()
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        processor.finish(.success("On Tuesday, no, Wednesday."))
        #expect(await eventually { controller.state == .correcting })
        #expect(output.pasted.isEmpty)
    }

    @Test func pastesTheCorrectedText() async {
        await dictateUntilCorrecting()
        controller.start()
        #expect(switches.beeps == 1)
        // Only while transcribing, because the audio is gone by now.
        controller.cancelTranscription()
        #expect(controller.state == .correcting)
        processor.finishCorrection("On Wednesday.")
        #expect(await eventually { controller.state == .idle })
        #expect(output.pasted == ["On Wednesday."])
        #expect(!cancelKey.isArmed)
    }

    @Test func escapeUsesTheOriginalWhileCorrecting() async throws {
        await dictateUntilCorrecting()
        let escape = try #require(cancelKey.action)
        escape()
        #expect(await eventually { controller.state == .idle })
        #expect(output.pasted == ["On Tuesday, no, Wednesday."])
        #expect(recordings.pending.isEmpty)
        #expect(controller.problem == nil)
        controller.useOriginal()
        #expect(controller.state == .idle)
    }

    @Test func quittingWhileCorrectingKeepsNoAudio() async {
        await dictateUntilCorrecting()
        controller.prepareToQuit()
        #expect(recordings.pending.isEmpty)
    }

    @Test func theWindowKeepsItsDictationsToItself() async {
        controller.toggle(into: .window)
        #expect(controller.destination == .window)
        #expect(controller.recordingStartedAt != nil)
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        processor.finish(.success("Hello"))
        #expect(await eventually { controller.state == .idle })
        #expect(output.pasted.isEmpty)
        #expect(log.events == ["saved"])
        // The shortcut pastes again afterwards.
        #expect(controller.destination == .cursor)
        #expect(controller.recordingStartedAt == nil)
        await dictate(.success("Again"))
        #expect(output.pasted == ["Again"])
    }

    @Test func addsMoreToAnEarlierTranscript() async {
        final class Appended { var pairs: [[UUID]] = [] }
        let appended = Appended()
        var services = services
        services.append = { appended.pairs.append([$0, $1]) }
        let controller = DictationController(services: services)
        let earlier = UUID(), more = Transcript(text: "And bread.")
        controller.toggle(into: .appending(earlier))
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        processor.finish(transcript: .success(more))
        #expect(await eventually { controller.state == .idle })
        #expect(appended.pairs == [[more.id, earlier]])
        #expect(output.pasted.isEmpty)
    }

    @Test func neverDeletesARecordingDuringItsRetry() async {
        let failed = Recording(url: URL(filePath: "/dev/null"))
        recordings.pending = [failed]
        controller.retry(failed)
        controller.discardExpiredRecordings()
        #expect(recordings.pending == [failed])
        #expect(await eventually { processor.isWaiting })
        processor.finish(.failure(FakeError()))
        #expect(await eventually { controller.state == .idle })
        controller.discardExpiredRecordings()
        #expect(recordings.pending.isEmpty)
    }

    @Test func ignoresVeryShortRecordings() {
        recorder.length = 0.29
        controller.toggle()
        controller.toggle()
        #expect(controller.state == .idle)
        #expect(recordings.discarded == recordings.created)
        #expect(controller.problem == nil)
    }

    @Test(arguments: [0.5, 4.9, 5]) func onlyAShortSilenceIsForgotten(length: Double) async {
        recorder.length = length
        await dictate(.failure(VendorError(vendor: .parakeet, reason: .noSpeech)))
        #expect((controller.problem == nil) == (length < 5))
        #expect(recordings.pending.isEmpty == (length < 5))
    }

    @Test func aShortRecordingThatFailsOtherwiseIsKept() async {
        recorder.length = 1.5
        await dictate(.failure(TranscriptionError.noNetwork))
        #expect(controller.problem != nil)
        #expect(recordings.pending.count == 1)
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

    /// The processor only notices at the end, as Parakeet may.
    @Test(arguments: [true, false]) func escapeWhileTranscribingKeepsTheRecording(finishesAnyway: Bool) async {
        controller.toggle()
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        cancelKey.action?()
        #expect(controller.state == .idle)
        #expect(!cancelKey.isArmed)
        #expect(recordings.pending == recordings.created)
        #expect(recordings.discarded.isEmpty)
        #expect(controller.problem == nil)

        // The end of the cancelled one changes nothing for the next dictation.
        controller.toggle()
        processor.finish(finishesAnyway ? .success("Late") : .failure(CancellationError()))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(controller.state == .recording)
        #expect(cancelKey.isArmed)
        #expect(controller.problem == nil)
        #expect(output.pasted.isEmpty)
    }

    @Test func aCancelledTranscriptionCanBeRetried() async throws {
        controller.toggle()
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        controller.cancelTranscription()
        processor.finish(.failure(CancellationError()))
        controller.retry(try #require(recordings.pending.first))
        #expect(controller.state == .transcribing)
        #expect(await eventually { processor.processed.count == 2 && processor.isWaiting })
        processor.finish(.success("Again"))
        #expect(await eventually { controller.state == .idle })
        #expect(output.copied == ["Again"])
        #expect(recordings.pending.isEmpty)
    }

    @Test func cancelTranscriptionDoesNothingOtherwise() {
        controller.cancelTranscription()
        #expect(controller.state == .idle)
        controller.toggle()
        controller.cancelTranscription()
        #expect(controller.state == .recording)
        #expect(recordings.pending.isEmpty)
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
        await dictate(.failure(VendorError(vendor: .google, reason: .invalidAPIKey)))
        #expect(switches.alerts.map(\.remedy) == [.vendorSettings])
        controller.clearProblem(fixedBy: .vendorSettings)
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
        switches.hasVendor = false
        controller.toggle()
        #expect(controller.state == .idle)
        #expect(recordings.created.isEmpty)
        #expect(switches.alerts == [.missingKey])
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

    @Test func releaseDuringTheQuestionMeansDoNotRecord() async {
        microphone.status = .undecided
        controller.start()
        #expect(await eventually { microphone.isAsking })
        controller.stop()
        microphone.reply(true)
        #expect(await eventually { controller.state == .idle })
        #expect(recorder.starts == 0)
    }

    /// A short press ends with `cancel`, not `stop`.
    @Test func cancelDuringTheQuestionMeansDoNotRecord() async {
        microphone.status = .undecided
        controller.start()
        #expect(await eventually { microphone.isAsking })
        controller.cancel()
        microphone.reply(true)
        #expect(await eventually { controller.state == .idle })
        #expect(recorder.starts == 0)
    }

    @Test func startAndStopNeverDoTheOpposite() {
        controller.stop()
        #expect(controller.state == .idle)
        controller.start()
        controller.start()
        #expect(controller.state == .recording)
        #expect(controller.inputLevel == 0.5)
        controller.stop()
        controller.stop()
        #expect(controller.state == .transcribing)
        #expect(controller.inputLevel == 0)
        controller.start()
        #expect(switches.beeps == 1)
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

    @Test func copiedTextIsGoodNewsAndNotAProblem() async {
        output.outcome = .copied
        await dictate(.success("Hello"))
        #expect(controller.problem == nil)
        #expect(controller.notice == "The text is on the clipboard. Press Command-V to paste it.")
        #expect(StatusIcon(controller) == .notice)
        #expect(switches.beeps == 0 && switches.alerts.isEmpty)
        controller.toggle()
        #expect(controller.notice == nil)
    }

    @Test func copiedTextStillSaysThatTheRecordingStoppedEarly() async {
        output.outcome = .copied
        controller.toggle()
        recorder.onUnexpectedStop?()
        #expect(await eventually { processor.isWaiting })
        processor.finish(.success("Half"))
        #expect(await eventually { controller.state == .idle })
        #expect(controller.notice != nil)
        #expect(controller.problem == .stoppedEarly)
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
        controller.retry(newer)
        controller.retry(older)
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
