import Foundation
import Observation
import ParakeetCore
import SpillQuillCore

/// Turning corrections on, which downloads the model the first time, and off again.
@MainActor
@Observable
final class CorrectionModel {
    typealias Status = ParakeetModel.Status

    /// What is downloaded, in bytes.
    static let size = ModelSource.spillCheck.size

    /// Whether the model is there. It may be there while corrections are off.
    private(set) var status: Status
    var asksToRemove = false

    @ObservationIgnored private let engine: any LocalModel
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var download: Task<Void, Never>?

    init(engine: any LocalModel, settings: AppSettings) {
        self.engine = engine
        self.settings = settings
        status = engine.isDownloaded ? .ready : .off
        // Someone deleted the model in the Finder. Turning corrections on again downloads it.
        if status == .off, settings.correctsText { settings.setCorrectsText(false) }
    }

    var isOn: Bool { status == .ready && settings.correctsText }

    /// Loads the model when the app starts, so that the first dictation does not wait for it.
    func start() {
        guard isOn else { return }
        Task { [engine] in await engine.prepare() }
    }

    func turnOn() {
        guard download == nil, !isOn else { return }
        guard status != .ready else {
            settings.setCorrectsText(true)
            return start()
        }
        status = .downloading(0)
        download = Task { [engine] in
            var failure: String?
            do {
                // Also loads the model.
                try await engine.download { [weak self] fraction in
                    Task { @MainActor in self?.downloaded(fraction) }
                }
            } catch {
                failure = error.localizedDescription
            }
            defer { download = nil }
            if Task.isCancelled {
                try? await engine.delete()
                status = .off
            } else if let failure {
                status = .failed("SpillCheck could not be set up. \(failure)")
            } else {
                status = .ready
                settings.setCorrectsText(true)
            }
        }
    }

    func cancel() { download?.cancel() }

    /// Keeps the download, and gives the memory back.
    func turnOff() {
        settings.setCorrectsText(false)
        Task { [engine] in await engine.unload() }
    }

    func remove() async {
        settings.setCorrectsText(false)
        do {
            try await engine.delete()
            status = .off
        } catch {
            status = .failed("SpillCheck could not be deleted. \(error.localizedDescription)")
        }
    }

    /// Each step arrives on its own, so an older one may come last.
    private func downloaded(_ fraction: Double) {
        guard case .downloading(let before) = status, fraction > before else { return }
        status = fraction < 1 ? .downloading(fraction) : .preparing
    }
}
