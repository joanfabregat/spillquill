// Transcribes every recording in a list.tsv with the engine of the apps:
//
//     engine FOLDER_OF_MODELS RECORDINGS OUTPUT.tsv [WORD,WORD...] [FOLDER_OF_STYLE]
//
// The folder of models holds "parakeet-ultra-long". The words are a Personal Dictionary,
// and may be "". The folder of a style holds its Decoder.mlmodelc and JointDecisionv3.mlmodelc.
import Foundation
import ParakeetCore

func mostMemory() -> Int {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return Int(info.ledger_phys_footprint_peak / 1_000_000)
}

let arguments = CommandLine.arguments
guard arguments.count >= 4 else { print("usage: see main.swift"); exit(64) }
let recordings = URL(filePath: arguments[2])
let keywords = arguments.count > 4 ? arguments[4].split(separator: ",").map(String.init) : []
// Nothing to download: the models are there already.
let runner = ParakeetRunner(directory: URL(filePath: arguments[1]), source: ModelSource(folder: recordings, files: []))
let clock = ContinuousClock()
let loading = await clock.measure { await runner.prepare() }
if arguments.count > 5 {
    let style = URL(filePath: arguments[5])
    // With a recording, because Core ML leaves part of the work to the first use.
    let recording = recordings.appending(path: try FileManager.default.contentsOfDirectory(atPath: recordings.path()).filter { $0.hasSuffix(".wav") }.sorted()[0])
    func time() async throws -> Duration { try await clock.measure { _ = try await runner.transcribe(fileAt: recording) } }
    _ = try await time()
    for _ in 1...5 {
        await runner.use(style: nil)
        _ = try await time()
        let standard = try await time()
        await runner.use(style: style)
        let (first, second) = (try await time(), try await time())
        print("One recording: \(standard) before the switch, \(first) with the switch, \(second) after it")
    }
}

var output = "", times: [String: [Double]] = [:]
for line in try String(contentsOf: recordings.appending(path: "list.tsv"), encoding: .utf8).split(separator: "\n").dropFirst() {
    let columns = line.split(separator: "\t").map(String.init)
    var text = ""
    let time = try await clock.measure { text = try await runner.transcribe(fileAt: recordings.appending(path: columns[0]), keywords: keywords) }
    // The engine then wrote in the standard style, which would be measured instead.
    if await runner.styleFailed { print("The style does not work"); exit(1) }
    times[columns[1], default: []].append(time / .seconds(1))
    output += "\(columns[0])\t\(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))\n"
}
try output.write(to: URL(filePath: arguments[3]), atomically: true, encoding: .utf8)
print("Loaded in \(loading), then \(times.values.joined().reduce(0, +)) s in all, memory at most \(mostMemory()) MB")
for (name, values) in times.sorted(by: { $0.key < $1.key }) {
    print(name, String(format: "%.3f s each", values.sorted()[values.count / 2]))
}
