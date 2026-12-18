import AVFoundation
import Observation

struct Microphone: Codable, Equatable, Identifiable {
    /// Stays the same when the microphone is unplugged and connected again.
    let id: String
    let name: String
}

/// Which microphones there are right now.
@MainActor
protocol MicrophoneListing {
    var connected: [Microphone] { get }
    var systemDefault: Microphone? { get }
}

struct SystemMicrophones: MicrophoneListing {
    var connected: [Microphone] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices.map(Microphone.init)
    }

    var systemDefault: Microphone? {
        AVCaptureDevice.default(for: .audio).map(Microphone.init)
    }
}

extension Microphone {
    init(_ device: AVCaptureDevice) {
        self.init(id: device.uniqueID, name: device.localizedName)
    }
}

/// The microphone to record with. Only for this app: the Mac's own sound settings stay as they are.
@MainActor
@Observable
final class MicrophoneChoice {
    static let defaultsKey = "microphone"

    /// Nil follows the Mac's sound settings.
    private(set) var selected: Microphone?

    private let defaults: UserDefaults
    private let microphones: any MicrophoneListing

    init(defaults: UserDefaults, microphones: any MicrophoneListing) {
        self.defaults = defaults
        self.microphones = microphones
        selected = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(Microphone.self, from: $0) }
    }

    var connected: [Microphone] { microphones.connected }
    var systemDefault: Microphone? { microphones.systemDefault }

    /// The selected microphone if it is connected. While it is not, the Mac's default takes over, and the
    /// selection is kept for when it comes back.
    var connectedSelection: Microphone? {
        selected.flatMap { selected in connected.first { $0.id == selected.id } }
    }

    /// What a recording would use right now. Nil if there is no microphone at all.
    var inUse: Microphone? { connectedSelection ?? systemDefault }

    func select(_ microphone: Microphone?) {
        selected = microphone
        defaults.set(microphone.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.defaultsKey)
    }
}
