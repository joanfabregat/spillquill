import Foundation

/// Runs something later. Replaced in tests, so that they do not depend on real time.
@MainActor
protocol Scheduling: AnyObject {
    var now: Duration { get }
    /// Returns a function that cancels the action.
    func after(_ delay: Duration, _ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void
}

@MainActor
final class SystemScheduler: Scheduling {
    private let start = ContinuousClock.now
    var now: Duration { start.duration(to: .now) }

    func after(_ delay: Duration, _ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        let task = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { action() }
        }
        return { task.cancel() }
    }
}

/// Turns presses of one key into dictation: hold to record until released, or press twice to record
/// hands-free until the next press. Pressing twice to stop works as well.
@MainActor
final class PressGesture {
    struct Actions {
        var isRecording: @MainActor () -> Bool
        var start: @MainActor () -> Void
        var stop: @MainActor () -> Void
        var cancel: @MainActor () -> Void
    }

    /// Short, so that the first word is not lost, but long enough that a tap, or Globe with another key,
    /// does not switch the microphone on. Turning it on can disturb what Bluetooth headphones are playing.
    static let holdDelay = Duration.milliseconds(150)
    /// A release before this was a slow tap rather than a hold.
    static let longestTap = Duration.milliseconds(300)
    static let doublePressWindow = Duration.milliseconds(350)
    /// After this, another key is more likely an accident than a combination, so the recording goes on.
    static let combinationWindow = Duration.seconds(1)

    /// Somebody who started with two presses often stops with two. The second must not start a new recording.
    static let secondStopWindow = Duration.milliseconds(500)

    private enum Phase {
        case idle, pressed, holding, tappedOnce, ignoringRelease
    }

    private let actions: Actions
    private let scheduler: any Scheduling
    private var phase = Phase.idle
    private var pressedAt = Duration.zero
    private var stoppedAt: Duration?
    private var cancelTimer: (@MainActor () -> Void)?

    init(actions: Actions, scheduler: any Scheduling = SystemScheduler()) {
        self.actions = actions
        self.scheduler = scheduler
    }

    func press() {
        stopTimer()
        if actions.isRecording() {
            phase = .ignoringRelease
            stoppedAt = scheduler.now
            actions.stop()
        } else if let stoppedAt, scheduler.now - stoppedAt < Self.secondStopWindow {
            phase = .ignoringRelease
            self.stoppedAt = nil
        } else if phase == .tappedOnce {
            phase = .ignoringRelease
            actions.start()
        } else {
            phase = .pressed
            pressedAt = scheduler.now
            cancelTimer = scheduler.after(Self.holdDelay) { [weak self] in
                guard let self, phase == .pressed else { return }
                phase = .holding
                actions.start()
            }
        }
    }

    func release() {
        stopTimer()
        switch phase {
        case .pressed:
            waitForSecondPress()
        case .holding where scheduler.now - pressedAt < Self.longestTap:
            actions.cancel()
            waitForSecondPress()
        case .holding:
            phase = .idle
            actions.stop()
        case .idle, .tappedOnce, .ignoringRelease:
            phase = .idle
        }
    }

    /// Another key was pressed, so this is probably a combination such as Globe-Left Arrow.
    func interrupt() {
        switch phase {
        case .pressed, .tappedOnce:
            stopTimer()
            phase = .idle
        case .holding where scheduler.now - pressedAt < Self.combinationWindow:
            phase = .idle
            actions.cancel()
        case .idle, .holding, .ignoringRelease:
            break
        }
    }

    private func waitForSecondPress() {
        phase = .tappedOnce
        cancelTimer = scheduler.after(Self.doublePressWindow) { [weak self] in
            if self?.phase == .tappedOnce { self?.phase = .idle }
        }
    }

    private func stopTimer() {
        cancelTimer?()
        cancelTimer = nil
    }
}
