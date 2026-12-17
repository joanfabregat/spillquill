import Foundation
import Observation

/// Tells the developer's own Umami server that the app was opened, to learn how many people use it. It sends the
/// version and nothing else. The user decides.
@MainActor
@Observable
final class LaunchCounter {
    static let defaultsKey = "countsLaunches"
    static let address = URL(string: "https://umami.ffinfra.com/p/ASUTg2ZTq")!

    private(set) var isOn: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let version: String?
    @ObservationIgnored private let send: @Sendable (URLRequest) async -> Void

    init(
        defaults: UserDefaults = .standard,
        version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        send: @escaping @Sendable (URLRequest) async -> Void = LaunchCounter.send
    ) {
        self.defaults = defaults
        self.version = version
        self.send = send
        isOn = defaults.object(forKey: Self.defaultsKey) as? Bool ?? Edition.countsLaunchesByDefault
    }

    func set(_ isOn: Bool) {
        self.isOn = isOn
        defaults.set(isOn, forKey: Self.defaultsKey)
    }

    /// Copies that somebody built from the source do not count.
    @discardableResult
    func count() -> Task<Void, Never>? {
        guard isOn, let version, !version.hasSuffix("-dev") else { return nil }
        var request = URLRequest(url: Self.address)
        // Umami ignores names that do not look like a browser's.
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) SpillQuill/\(version)", forHTTPHeaderField: "User-Agent"
        )
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return Task { [send] in await send(request) }
    }

    /// Keeps no cookies. One attempt is enough, because it does not matter if a launch is missed.
    private nonisolated static func send(_ request: URLRequest) async {
        let session = URLSession(configuration: .ephemeral)
        _ = try? await session.data(for: request)
        session.finishTasksAndInvalidate()
    }
}
