import AVFoundation
import CoreAudio
import IOKit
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
    /// The one in the Mac itself. Nil if there is none, or if the lid is closed, which switches it off.
    var builtIn: Microphone? { get }
    func isBluetooth(_ microphone: Microphone) -> Bool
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

    var builtIn: Microphone? {
        guard !Self.isLidClosed else { return nil }
        // A headset in the headphone socket counts as built in as well, but has another ID.
        return AVCaptureDevice(uniqueID: "BuiltInMicrophoneDevice").map(Microphone.init)
    }

    func isBluetooth(_ microphone: Microphone) -> Bool {
        guard let device = AVCaptureDevice(uniqueID: microphone.id) else { return false }
        return [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE]
            .contains(UInt32(bitPattern: device.transportType))
    }

    /// False on a Mac without a lid.
    private static var isLidClosed: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        let state = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, nil, 0)
        return state?.takeRetainedValue() as? Bool ?? false
    }
}

extension Microphone {
    init(_ device: AVCaptureDevice) {
        self.init(id: device.uniqueID, name: device.localizedName)
    }
}

/// Why another microphone is better, and which.
struct BluetoothWarning: Equatable {
    let isAirPods: Bool
    let builtIn: Microphone?

    var text: String {
        (isAirPods ? "AirPods" : "Bluetooth microphones")
            + " start recording with a delay, so your first words can get lost. "
            + (builtIn == nil ? "A microphone with a cable starts faster." : "Your Mac’s own microphone starts faster.")
    }
}

/// The microphone to record with. Only for this app: the Mac's own sound settings stay as they are.
@MainActor
@Observable
final class MicrophoneChoice {
    static let defaultsKey = "microphone"

    /// Nil follows the Mac's sound settings.
    private(set) var selected: Microphone?

    /// What was there at the last refresh. Views that read the microphones are drawn again when it changes.
    private var known: [Microphone?] = []

    private let defaults: UserDefaults
    private let microphones: any MicrophoneListing

    init(defaults: UserDefaults, microphones: any MicrophoneListing) {
        self.defaults = defaults
        self.microphones = microphones
        selected = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(Microphone.self, from: $0) }
    }

    var connected: [Microphone] {
        _ = known
        return microphones.connected
    }

    var systemDefault: Microphone? {
        _ = known
        return microphones.systemDefault
    }

    /// Bluetooth microphones start with a delay. Nil if another one is in use.
    var bluetoothWarning: BluetoothWarning? {
        guard let inUse, microphones.isBluetooth(inUse) else { return nil }
        return BluetoothWarning(
            isAirPods: inUse.name.localizedCaseInsensitiveContains("AirPods"), builtIn: microphones.builtIn
        )
    }

    /// Nothing tells when a microphone is connected or the Mac's default changes.
    func refresh() {
        let current = [microphones.systemDefault, microphones.builtIn] + microphones.connected
        if current != known { known = current }
    }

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
