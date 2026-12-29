import Foundation
import Observation

/// One of the styles that the settings offer. The apps show whatever is in this list.
public struct StyleOption: Identifiable, Sendable {
    /// Nil for the model's own style, which needs no download.
    public let style: WritingStyle?
    public let title: String
    public let note: String
    public let example: String

    public var id: String { title }

    public static let all = [
        StyleOption(style: nil, title: "Standard", note: "With full punctuation", example: "I’m gonna be late, sorry."),
        StyleOption(style: .casual, title: "Casual", note: "No period after a single short sentence", example: "I’m gonna be late, sorry"),
        StyleOption(style: .formal, title: "Formal", note: "Without shortened words", example: "I am going to be late, sorry."),
    ]
}

/// The style that the user chose, and the download of each. The choice stays on this device: another one would have to
/// download the style first, which nobody asked it to do.
@MainActor
@Observable
public final class StyleChoice {
    public enum Status: Equatable, Sendable {
        case missing, ready
        /// From 0 to 1.
        case downloading(Double)
        case failed(String)
        /// Chosen, but it does not work, so Parakeet writes in its own style.
        case unusable
    }

    static let key = "parakeetStyle"

    /// Nil for the model's own style.
    public private(set) var current: WritingStyle?
    /// To be used as soon as it is downloaded.
    public private(set) var next: WritingStyle?
    private var statuses: [String: Status] = [:]
    private var isUnusable = false

    @ObservationIgnored private let runner: ParakeetRunner
    @ObservationIgnored private let styles: [WritingStyle]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var downloads: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var applying: Task<Void, Never>?

    public convenience init(runner: ParakeetRunner, defaults: UserDefaults) {
        self.init(runner: runner, styles: StyleOption.all.compactMap(\.style), defaults: defaults)
    }

    init(runner: ParakeetRunner, styles: [WritingStyle], defaults: UserDefaults) {
        (self.runner, self.styles, self.defaults) = (runner, styles, defaults)
        readDisk()
        // Without the model there is nothing to choose. The files may be gone while the choice came back from a backup.
        if runner.isDownloaded {
            let name = defaults.string(forKey: Self.key)
            current = styles.first { $0.name == name }
        } else {
            defaults.removeObject(forKey: Self.key)
        }
        if current != nil { apply() }
        let check: @Sendable () -> Void = { [weak self] in Task { @MainActor in await self?.checkStyle() } }
        Task { await runner.onStyleProblem(check) }
    }

    public func status(of style: WritingStyle) -> Status {
        let status = statuses[style.name] ?? .missing
        return style == current && (isUnusable || status == .missing) ? .unusable : status
    }

    /// Writes in this style from the next dictation on. Downloads it first if need be, and goes on as before meanwhile.
    public func choose(_ style: WritingStyle?) {
        next = nil
        guard let style else { return use(nil) }
        switch status(of: style) {
        case .ready: use(style)
        case .downloading: next = style
        case .missing, .failed: download(style)
        // Only on request, with `download`.
        case .unusable: break
        }
    }

    /// Also fetches a style again that does not work.
    public func download(_ style: WritingStyle) {
        guard downloads[style.name] == nil else { return }
        let isRepair = status(of: style) == .unusable
        if isRepair { use(nil) }
        next = style
        statuses[style.name] = .downloading(0)
        downloads[style.name] = Task { [runner] in
            var failure: String?
            do {
                // Its files are there, but something is wrong with them.
                if isRepair { try await runner.delete(style) }
                try await runner.download(style) { fraction in
                    Task { @MainActor in self.downloaded(fraction, of: style) }
                }
            } catch {
                failure = error.localizedDescription
            }
            defer { downloads[style.name] = nil }
            if Task.isCancelled {
                try? await runner.delete(style)
                statuses[style.name] = .missing
            } else if let failure {
                // What has arrived stays, so that another try goes on from there.
                statuses[style.name] = .failed("The download did not finish. \(failure)")
            } else {
                statuses[style.name] = .ready
                if next == style { use(style) }
            }
            if next == style { next = nil }
        }
    }

    public func cancel(_ style: WritingStyle) { downloads[style.name]?.cancel() }

    public func remove(_ style: WritingStyle) async {
        if current == style { use(nil) }
        do {
            try await runner.delete(style)
            statuses[style.name] = .missing
        } catch {
            statuses[style.name] = .failed("\(style.name.capitalized) could not be deleted. \(error.localizedDescription)")
        }
    }

    /// After the model was deleted, and its styles with it.
    public func reset() {
        downloads.values.forEach { $0.cancel() }
        next = nil
        use(nil)
        readDisk()
    }

    private func use(_ style: WritingStyle?) {
        (current, isUnusable) = (style, false)
        if let style { defaults.set(style.name, forKey: Self.key) } else { defaults.removeObject(forKey: Self.key) }
        apply()
    }

    /// One after the other, so that the last choice wins.
    private func apply() {
        applying = Task { [runner, applying, folder = current.map(runner.folder)] in
            await applying?.value
            await runner.use(style: folder)
        }
    }

    private func checkStyle() async {
        await applying?.value
        let failed = await runner.styleFailed
        isUnusable = failed && current != nil
    }

    private func readDisk() {
        for style in styles { statuses[style.name] = runner.isDownloaded(style) ? .ready : .missing }
    }

    /// Each step arrives on its own, so an older one may come last.
    private func downloaded(_ fraction: Double, of style: WritingStyle) {
        guard case .downloading(let before) = statuses[style.name], fraction > before else { return }
        statuses[style.name] = .downloading(fraction)
    }
}
