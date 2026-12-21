import Foundation
import Observation

/// Listens to the chosen microphone so that the user can see that it works. Nothing is written to disk.
@MainActor
@Observable
final class MicrophoneCheck {
    /// From 0 to 1.
    private(set) var level = 0.0
    private(set) var errorMessage: String?

    @ObservationIgnored private let choice: MicrophoneChoice
    @ObservationIgnored private let listen: @MainActor (Microphone) throws -> any MicrophoneLevel
    @ObservationIgnored private var source: (any MicrophoneLevel)?
    /// Also set if it could not be started, so that it is not tried again and again.
    @ObservationIgnored private var listensTo: String?
    @ObservationIgnored private var selection: String?
    @ObservationIgnored private var loop: Task<Void, Never>?

    init(
        choice: MicrophoneChoice,
        listen: @escaping @MainActor (Microphone) throws -> any MicrophoneLevel = MicrophoneCheck.listenForReal
    ) {
        self.choice = choice
        self.listen = listen
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            var round = 0
            while !Task.isCancelled {
                // Looking for microphones takes longer than reading the level, so it happens once a second.
                self?.update(looksForChanges: round % 10 == 0)
                round += 1
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        close()
        errorMessage = nil
    }

    func update(looksForChanges: Bool) {
        if looksForChanges { choice.refresh() }
        if looksForChanges || selection != choice.selected?.id {
            selection = choice.selected?.id
            let microphone = choice.inUse
            if microphone?.id != listensTo { open(microphone) }
        }
        level = source.map { AudioRecorder.level(decibels: $0.averagePower) } ?? 0
    }

    private func open(_ microphone: Microphone?) {
        close()
        errorMessage = nil
        guard let microphone else { return }
        listensTo = microphone.id
        do { source = try listen(microphone) } catch { errorMessage = error.localizedDescription }
    }

    private func close() {
        source?.stop()
        source = nil
        listensTo = nil
        level = 0
    }

    private static func listenForReal(to microphone: Microphone) throws -> any MicrophoneLevel {
        let recording = try MicrophoneRecording(url: nil, microphoneID: microphone.id)
        try recording.start()
        return recording
    }
}

protocol MicrophoneLevel: AnyObject {
    /// In decibels below the maximum.
    var averagePower: Float { get }
    func stop()
}

extension MicrophoneRecording: MicrophoneLevel {}
