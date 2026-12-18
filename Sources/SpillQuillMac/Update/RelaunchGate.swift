/// Holds back the restart for an update while the user dictates.
@MainActor
final class RelaunchGate {
    private let isDictating: @MainActor () -> Bool
    private var isRestarting = false
    private var waiting: (() -> Void)?

    init(isDictating: @escaping @MainActor () -> Bool) {
        self.isDictating = isDictating
    }

    /// Returns whether the restart has to wait. If so, `restart` is called after the dictation.
    func holdsBack(_ restart: @escaping () -> Void) -> Bool {
        guard isDictating() else {
            isRestarting = true
            return false
        }
        waiting = { [weak self] in
            self?.isRestarting = true
            restart()
        }
        return true
    }

    /// Between the go-ahead and the moment the installer asks the app to quit, a new dictation can start.
    /// If one did, this returns false, and `quit` is called after it. The installer waits for as long as it takes.
    func allowsQuitting(otherwise quit: @escaping () -> Void) -> Bool {
        guard isRestarting, isDictating() else { return true }
        waiting = quit
        return false
    }

    func dictationChanged() {
        guard waiting != nil else { return }
        Task {
            // Not right away: the controller may be between two states, or about to show a problem.
            guard !isDictating(), let action = waiting else { return }
            waiting = nil
            action()
        }
    }

    /// The update ended without a restart.
    func reset() {
        isRestarting = false
        waiting = nil
    }
}
