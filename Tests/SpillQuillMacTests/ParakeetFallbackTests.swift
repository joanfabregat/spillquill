import AppKit
import Testing
import SpillQuillCore
@testable import SpillQuillMac

/// What the user sees when Parakeet stands in for the chosen vendor.
@MainActor
struct ParakeetFallbackIndicationTests {
    private final class Connection {
        var isOffline = false
    }

    private let storage = TemporaryDefaults()
    private let directory = TemporaryDirectory()
    private let log = EventLog()
    private let recordings = FakeRecordings()
    private let processor: FakeProcessor
    private let connection = Connection()
    private let vendors: VendorChoice
    private let fallback: ParakeetFallback
    private let controller: DictationController

    init() {
        processor = FakeProcessor(recordings: recordings, log: log)
        vendors = VendorChoice(ready: [.openAI, .parakeet], defaults: storage.defaults)
        vendors.select(.openAI)
        fallback = ParakeetFallback(choice: vendors)
        controller = DictationController(
            services: .init(
                recordingFormat: { .m4a }, microphone: FakeMicrophone(), recorder: FakeRecorder(),
                recordings: recordings, processor: processor, output: FakeOutput(log: log), cancelKey: FakeCancelKey(),
                beep: {}, vendor: { [vendors] in vendors.current },
                isOffline: { [connection] in connection.isOffline }
            ),
            standInLength: .milliseconds(50)
        )
    }

    private func makeMenu() -> StatusMenu {
        let menu = StatusMenu(
            controller: controller, history: HistoryStore(directory: directory.url),
            usage: UsageStore(directory: directory.url.appending(path: "usage")), recordings: recordings,
            shortcut: GlobalShortcut(defaults: storage.defaults, hotKeys: FakeHotKeys()),
            microphone: MicrophoneChoice(defaults: storage.defaults, microphones: FakeMicrophones()),
            vendors: vendors, fallback: fallback,
            actions: .init(
                copy: { _ in }, selectVendor: { _ in }, discard: { _ in }, fix: { _ in }, openWindow: {}, openSettings: {},
                openAbout: {}, quit: {}
            )
        )
        menu.rebuild()
        return menu
    }

    @Test func marksOnlyARecordingThatStartsOffline() {
        controller.toggle()
        #expect(controller.state == .recording && !controller.startedOffline)
        controller.cancel()
        connection.isOffline = true
        controller.toggle()
        #expect(controller.startedOffline)
        controller.cancel()
        #expect(!controller.startedOffline)
    }

    @Test func namesParakeetForAMomentAfterItStoodIn() async {
        controller.toggle()
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        processor.finish(transcript: .success(Transcript(text: "Hello", vendor: .parakeet)))
        #expect(await eventually { controller.state == .idle })
        #expect(controller.standIn == .parakeet)
        #expect(StatusIcon(controller) == .byParakeet)
        #expect(StatusIcon.byParakeet.capsule != nil)
        #expect(await eventually { controller.standIn == nil })
        #expect(StatusIcon(controller) == .idle)
    }

    @Test func saysNothingWhenTheChosenVendorTranscribed() async {
        controller.toggle()
        controller.toggle()
        #expect(await eventually { processor.isWaiting })
        processor.finish(transcript: .success(Transcript(text: "Hello", vendor: .openAI)))
        #expect(await eventually { controller.state == .idle })
        #expect(controller.standIn == nil)
    }

    @Test func menuShowsTheOfflineState() throws {
        let menu = makeMenu()
        func parakeet() throws -> String {
            try #require(menu.menu.items.first { $0.title.hasPrefix("Parakeet") }).title
        }
        func explanation() -> NSMenuItem? {
            menu.menu.items.first { $0.title.hasPrefix("No connection") }
        }
        #expect(menu.header.badge == .ready)
        #expect(explanation() == nil)
        #expect(try parakeet().hasPrefix("Parakeet · on this Mac"))

        fallback.isOnline = false
        menu.rebuild()
        #expect(menu.header.badge == .offline)
        #expect(MenuHeader.Badge.offline.text == "Offline")
        let text = try #require(explanation()).title.replacingOccurrences(of: "\n", with: " ")
        #expect(text == "No connection: Parakeet transcribes on this Mac until OpenAI is reachable again.")
        #expect(try parakeet().hasPrefix("Parakeet · in use now"))
        // The choice stays.
        #expect(menu.menu.items.first { $0.title.hasPrefix("OpenAI") }?.state == .on)
        #expect(menu.menu.items.first { $0.title.hasPrefix("Parakeet") }?.state == .off)

        fallback.isOnline = true
        menu.rebuild()
        #expect(menu.header.badge == .ready)
        #expect(explanation() == nil)
    }

    @Test func menuStaysQuietWithoutParakeet() {
        vendors.remove(.parakeet)
        vendors.select(.openAI)
        fallback.isOnline = false
        let menu = makeMenu()
        #expect(menu.header.badge == .ready)
        #expect(!menu.menu.items.contains { $0.title.hasPrefix("No connection") })
    }

    @Test func bubbleMakesRoomForTheChip() {
        let capsule = Waveform().image(scale: 1.3, accessibilityDescription: "Recording")
        let image = CursorBubble.adding(CursorBubble.Chip(text: "Offline · Parakeet"), to: capsule)
        #expect(image.size.width > capsule.size.width + 60)
        #expect(image.size.height == capsule.size.height)
        // The capsule, not the whole bubble, sits under the cursor.
        let cursor = CGRect(x: 500, y: 400, width: 0, height: 18)
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let origin = CursorBubble.origin(near: cursor, in: area, size: image.size)
        #expect(origin.x + CursorBubble.size.width / 2 == 500)
    }
}
