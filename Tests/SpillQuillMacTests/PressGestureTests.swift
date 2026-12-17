import Testing
@testable import SpillQuillMac

@MainActor
struct PressGestureTests {
    private final class Dictation {
        var isRecording = false
        var events: [String] = []
    }

    private let dictation = Dictation()
    private let time = FakeScheduler()
    private let gesture: PressGesture

    init() {
        gesture = PressGesture(actions: .init(
            isRecording: { [dictation] in dictation.isRecording },
            start: { [dictation] in dictation.isRecording = true; dictation.events.append("start") },
            stop: { [dictation] in dictation.isRecording = false; dictation.events.append("stop") },
            cancel: { [dictation] in dictation.isRecording = false; dictation.events.append("cancel") }
        ), scheduler: time)
    }

    private func tap() {
        gesture.press()
        time.wait(milliseconds: 80)
        gesture.release()
    }

    @Test func holdRecordsUntilReleased() {
        gesture.press()
        time.wait(milliseconds: 3000)
        #expect(dictation.events == ["start"])
        gesture.release()
        #expect(dictation.events == ["start", "stop"])
    }

    @Test func pressingTwiceRecordsUntilTheNextPress() {
        tap()
        time.wait(milliseconds: 100)
        tap()
        time.wait(milliseconds: 60_000)
        #expect(dictation.events == ["start"])
        tap()
        time.wait(milliseconds: 1000)
        #expect(dictation.events == ["start", "stop"])
    }

    @Test func theStoppingPressDoesNotCountTowardsTheNextPair() {
        tap(); tap(); tap(); tap()
        time.wait(milliseconds: 1000)
        #expect(dictation.events == ["start", "stop"])
    }

    /// The second press of the pair used to record a moment of silence when it was held a little long.
    @Test(arguments: [100, 300]) func pressingTwiceToStopRecordsNothingNew(pause: Int) {
        dictation.isRecording = true
        tap()
        time.wait(milliseconds: pause)
        gesture.press()
        time.wait(milliseconds: 1000)
        gesture.release()
        #expect(dictation.events == ["stop"])
        // And the next dictation starts normally.
        gesture.press()
        time.wait(milliseconds: 200)
        #expect(dictation.events == ["stop", "start"])
    }

    @Test func oneTapDoesNothing() {
        tap()
        time.wait(milliseconds: 500)
        tap()
        time.wait(milliseconds: 500)
        #expect(dictation.events.isEmpty)
    }

    @Test func slowDoublePressStillWorks() {
        gesture.press()
        time.wait(milliseconds: 250)
        gesture.release()
        time.wait(milliseconds: 200)
        tap()
        #expect(dictation.events == ["start", "cancel", "start"])
    }

    @Test(arguments: [50, 500]) func aCombinationIsNotADictation(delay: Int) {
        gesture.press()
        time.wait(milliseconds: delay)
        gesture.interrupt()
        gesture.release()
        time.wait(milliseconds: 1000)
        #expect(!dictation.isRecording)
        #expect(dictation.events == (delay < 150 ? [] : ["start", "cancel"]))
    }

    @Test func anAccidentalKeyDoesNotLoseALongDictation() {
        gesture.press()
        time.wait(milliseconds: 5000)
        gesture.interrupt()
        gesture.release()
        #expect(dictation.events == ["start", "stop"])
    }

    @Test func anyPressStopsARecordingStartedFromTheMenu() {
        dictation.isRecording = true
        tap()
        #expect(dictation.events == ["stop"])
    }
}
