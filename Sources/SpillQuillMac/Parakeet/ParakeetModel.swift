import Foundation
import Observation
import SpillQuillCore

/// What the Parakeet settings need from the engine. Replaced in tests.
protocol LocalModel: Sendable {
    var folder: URL { get }
    var isDownloaded: Bool { get }
    func download() async throws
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
    static let size: Int64 = 615_000_000

    private(set) var status: Status
    var asksToRemove = false
    /// Called once the download has finished and Parakeet can be used.
    @ObservationIgnored var onReady: (@MainActor () -> Void)?

    @ObservationIgnored private let engine: any LocalModel
    @ObservationIgnored private let choice: VendorChoice
    @ObservationIgnored private var download: Task<Void, Never>?
    /// Whether Parakeet stands in for the chosen vendor right now.
    @ObservationIgnored private let standsIn: @MainActor () -> Bool

    init(engine: any LocalModel, choice: VendorChoice, standsIn: @escaping @MainActor () -> Bool = { false }) {
        self.engine = engine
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
        let progress = Task { [weak self] in
            while !Task.isCancelled {
                await self?.updateProgress()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        download = Task { [engine] in
            var failure: String?
            do {
                try await engine.download()
            } catch {
                failure = error.localizedDescription
            }
            progress.cancel()
            defer { download = nil }
            if Task.isCancelled {
                try? await engine.delete()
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
    }

    /// Keeps the model in memory only while it is the vendor in use, or stands in for it.
    func selectionChanged() {
        let isInUse = choice.current == .parakeet || standsIn()
        Task { [engine] in
            if isInUse { await engine.prepare() } else { await engine.unload() }
        }
    }

    private func updateProgress() async {
        let folder = engine.folder
        let bytes = await Task.detached { Self.bytes(in: folder) }.value
        // The answer may come in after the download ended.
        guard !Task.isCancelled else { return }
        let fraction = Double(bytes) / Double(Self.size)
        status = fraction < 0.98 ? .downloading(fraction) : .preparing
    }

    private nonisolated static func bytes(in folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else {
            return 0
        }
        return files.reduce(0) { total, file in
            total + Int64((try? (file as? URL)?.resourceValues(forKeys: keys).totalFileAllocatedSize) ?? 0)
        }
    }
}
