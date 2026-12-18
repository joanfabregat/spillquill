import Foundation
import Network

/// Tells whether the Mac has a usable connection, each time that changes. Nothing is sent to find out.
@MainActor
final class ConnectivityMonitor {
    private let monitor = NWPathMonitor()

    init(onChange: @escaping @MainActor (Bool) -> Void) {
        monitor.pathUpdateHandler = { path in
            let isOnline = path.status == .satisfied
            MainActor.assumeIsolated { onChange(isOnline) }
        }
        monitor.start(queue: .main)
    }

    deinit { monitor.cancel() }
}
