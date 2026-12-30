import AppKit

/// Names that depend on how the app was built. A bare `swift run` has no bundle id and keeps separate data.
enum AppIdentity {
    static let identifier = Bundle.main.bundleIdentifier ?? "spillquill-development"

    static let website = URL(string: "https://spillquill.joanfabregat.com")!
    static let privacyPolicy = URL(string: "https://spillquill.joanfabregat.com/privacy")!
    /// The model that corrects text, with how it was made and tested.
    static let spillCheck = URL(string: "https://huggingface.co/joanfabregat/spillcheck-0.8b")!
    /// How the engines were compared.
    static let accuracyTest = URL(string: "https://github.com/joanfabregat/spillquill/blob/main/docs/ACCURACY.md")!

    static var dataDirectory: URL {
        URL.applicationSupportDirectory.appending(path: identifier, directoryHint: .isDirectory)
    }

    /// Returns the copy of the app that started first, if this is not it.
    @MainActor
    static func olderInstance() -> NSRunningApplication? {
        guard let identifier = Bundle.main.bundleIdentifier else { return nil }
        let own = NSRunningApplication.current
        // Comparing start times keeps two copies opened together from both giving way to each other.
        func startsBefore(_ a: NSRunningApplication, _ b: NSRunningApplication) -> Bool {
            let (first, second) = (a.launchDate ?? .distantPast, b.launchDate ?? .distantPast)
            return first == second ? a.processIdentifier < b.processIdentifier : first < second
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .first { $0 != own && !$0.isTerminated && startsBefore($0, own) }
    }
}
