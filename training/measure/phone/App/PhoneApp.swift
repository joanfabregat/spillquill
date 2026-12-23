// Measures Parakeet on an iPhone: loading, speed, memory, and where the operations run. Not part of SpillQuill.
import CoreML
import SwiftUI

@main
struct PhoneApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct ContentView: View {
    @State private var log = (try? String(contentsOf: Measurement.file, encoding: .utf8)) ?? ""
    @State private var running = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(log.isEmpty ? "Keep the app open while it measures. The first run takes several minutes." : log)
                    .font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle("Parakeet test")
            .toolbar {
                ShareLink(item: log)
                Button(running ? "Running" : "Start") {
                    running = true
                    log = ""
                    UIApplication.shared.isIdleTimerDisabled = true
                    Task {
                        for await line in Measurement.run() { log += line + "\n" }
                        running = false
                        UIApplication.shared.isIdleTimerDisabled = false
                    }
                }.disabled(running)
            }
        }
    }
}

enum Measurement {
    static let file = URL.documentsDirectory.appending(path: "results.txt")

    static func run() -> AsyncStream<String> {
        AsyncStream { continuation in
            Task.detached(priority: .userInitiated) {
                try? Data().write(to: file)
                // Written at once, so that the last line survives when iOS ends the app for using too much memory.
                func say(_ line: String) {
                    continuation.yield(line)
                    if let handle = try? FileHandle(forWritingTo: file) {
                        _ = try? handle.seekToEnd()
                        try? handle.write(contentsOf: Data((line + "\n").utf8))
                        try? handle.close()
                    }
                }
                var system = utsname()
                uname(&system)
                let machine = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                say("\(machine), iOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
                say("Memory for this app: \(os_proc_available_memory() / 1_000_000) MB")
                for length in [15, 30, 60] {
                    do { try await measure(length, say) } catch { say("\(length) s failed: \(error)") }
                }
                say("Finished")
                continuation.finish()
            }
        }
    }

    private static func measure(_ length: Int, _ say: (String) -> Void) async throws {
        let parts = Bundle.main.resourceURL!.appending(path: "Models"), clock = ContinuousClock()
        let url = parts.appending(path: "multi_int8.mlmodelc"), function = "s\(length)"
        say("\n\(length) s: loading")
        var encoder: MLModel!
        for attempt in ["first", "second"] {
            encoder = nil
            let time = try await clock.measure {
                encoder = try await MLModel.load(contentsOf: url, configuration: configuration(.cpuAndNeuralEngine, function: function))
            }
            say("  \(attempt) load \(seconds(time))")
        }
        say("  \(try await placement(url, .cpuAndNeuralEngine, function: function))")
        func part(_ name: String) async throws -> MLModel {
            try await MLModel.load(contentsOf: parts.appending(path: name + ".mlmodelc"), configuration: configuration(.cpuOnly))
        }
        let names = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: parts.appending(path: "parakeet_v3_vocab.json")))
        let parakeet = Parakeet(
            windows: [Window(seconds: length, preprocessor: try await part("Preprocessor_\(length)"), encoder: encoder)],
            decoder: try await part("Decoder"), joint: try await part("JointDecisionv3"),
            vocabulary: Dictionary(uniqueKeysWithValues: names.map { (Int($0)!, $1) }))
        for name in ["short", "long"] {
            let audio = try samples(of: Bundle.main.resourceURL!.appending(path: "Models/\(name).wav"))
            for attempt in 1...3 {
                parakeet.timings = Timings()
                var text = ""
                let total = try clock.measure { text = try parakeet.transcribe(audio) }
                let times = parakeet.timings
                say("  \(name), \(audio.count / sampleRate) s, run \(attempt): \(seconds(total)), encoder \(seconds(times.encoder)), "
                    + "decoding \(seconds(times.decoding))\(attempt == 3 ? ", \(text.split(separator: " ").count) words" : "")")
            }
        }
        say("  memory \(Int(footprint().now)) MB, at most \(Int(footprint().peak)) MB, left \(os_proc_available_memory() / 1_000_000) MB, "
            + "heat \(ProcessInfo.processInfo.thermalState.rawValue) of 3")
    }
}
