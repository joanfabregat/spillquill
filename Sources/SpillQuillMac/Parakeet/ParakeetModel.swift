import Foundation
import Observation
import ParakeetCore
import SpillQuillCore

/// What the Parakeet settings need from the engine. Replaced in tests.
protocol LocalModel: Sendable {
    var isDownloaded: Bool { get }
    func download(progress: @escaping @Sendable (Double) -> Void) async throws
    func prepare() async
    func unload() async
    func delete() async throws
}

extension ParakeetEngine: LocalModel {}

/// Turning Parakeet on, which downloads it, and off again.
@MainActor
@Observable
final class ParakeetModel {
    enum Status: Equatable {
        case off, ready
        /// From 0 to 1.
        case downloading(Double)
        /// macOS is fitting the model to this Mac.
        case preparing
        case failed(String)
    }

    /// About what is downloaded, in bytes.
    static let size = ModelSource.ultra.size

    private(set) var status: Status
    var asksToRemove = false
    /// Called once the download has finished and Parakeet can be used.
    @ObservationIgnored var onReady: (@MainActor () -> Void)?

    /// The ways of writing that Parakeet can use.
    let styles: StyleChoice?

    @ObservationIgnored private let engine: any LocalModel
    @ObservationIgnored private let choice: VendorChoice
    @ObservationIgnored private var download: Task<Void, Never>?
    /// Whether Parakeet stands in for the chosen vendor right now.
    @ObservationIgnored private let standsIn: @MainActor () -> Bool

    init(
        engine: any LocalModel, choice: VendorChoice, styles: StyleChoice? = nil,
        standsIn: @escaping @MainActor () -> Bool = { false }
    ) {
        self.engine = engine
        self.styles = styles
        self.choice = choice
        self.standsIn = standsIn
        status = choice.ready.contains(.parakeet) ? .ready : .off
    }

    var isBusy: Bool { download != nil }

    /// Like `isBusy`, for views: it follows the status, which they can observe.
    var isWorking: Bool {
        switch status {
        case .downloading, .preparing: true
        case .off, .ready, .failed: false
        }
    }

    func turnOn() {
        guard download == nil, status != .ready else { return }
        status = .downloading(0)
        download = Task { [engine] in
            var failure: String?
            do {
                try await engine.download { [weak self] fraction in
                    Task { @MainActor in self?.downloaded(fraction) }
                }
            } catch {
                failure = error.localizedDescription
            }
            defer { download = nil }
            if Task.isCancelled {
                try? await engine.delete()
                styles?.reset()
                status = .off
            } else if let failure {
                status = .failed("The download did not finish. \(failure)")
            } else {
                status = .ready
                choice.add(.parakeet)
                selectionChanged()
                onReady?()
            }
        }
    }

    func cancel() { download?.cancel() }

    func remove() async {
        do {
            choice.remove(.parakeet)
            try await engine.delete()
            status = .off
        } catch {
            status = .failed("Parakeet could not be deleted. \(error.localizedDescription)")
        }
        styles?.reset()
    }

    /// Keeps the model in memory only while it is the vendor in use, or stands in for it.
    func selectionChanged() {
        let isInUse = choice.current == .parakeet || standsIn()
        Task { [engine] in
            if isInUse { await engine.prepare() } else { await engine.unload() }
        }
    }

    /// Each step arrives on its own, so an older one may come last.
    private func downloaded(_ fraction: Double) {
        guard case .downloading(let before) = status, fraction > before else { return }
        status = fraction < 1 ? .downloading(fraction) : .preparing
    }
}
