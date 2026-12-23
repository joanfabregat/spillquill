// Measures Parakeet on Core ML without a library:
//
//     measure ENCODER.mlmodelc PARTS_FOLDER SECONDS[,SECONDS...] ne|gpu|cpu [RECORDINGS OUTPUT.tsv [SHARD/SHARDS]]
//
// The parts folder holds Preprocessor_SECONDS.mlmodelc, Decoder.mlmodelc, JointDecisionv3.mlmodelc and
// parakeet_v3_vocab.json. Without recordings it only loads the model and shows where its operations run.
import CoreML
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments
guard arguments.count >= 5 else { print("usage: see main.swift"); exit(64) }
let encoderURL = URL(filePath: arguments[1]), parts = URL(filePath: arguments[2])
let lengths = arguments[3].split(separator: ",").map { Int($0)! }
let units: MLComputeUnits = ["ne": .cpuAndNeuralEngine, "gpu": .cpuAndGPU, "cpu": .cpuOnly][arguments[4]]!
let clock = ContinuousClock()

var windows: [Window] = []
for length in lengths {
    let before = footprint().now
    var encoder: MLModel!
    let loading = try await clock.measure { encoder = try await MLModel.load(contentsOf: encoderURL, configuration: configuration(units, function: "s\(length)")) }
    let preprocessor = try await MLModel.load(
        contentsOf: parts.appending(path: "Preprocessor_\(length).mlmodelc"), configuration: configuration(.cpuOnly))
    windows.append(Window(seconds: length, preprocessor: preprocessor, encoder: encoder))
    print("\(length) s: loaded in \(seconds(loading)), memory +\(Int(footprint().now - before)) MB")
    if arguments.count == 5 { print("   \(try await placement(encoderURL, units, function: "s\(length)"))") }
}
let vocabulary = try JSONDecoder().decode(
    [String: String].self, from: Data(contentsOf: parts.appending(path: "parakeet_v3_vocab.json")))
let parakeet = Parakeet(
    windows: windows,
    decoder: try await MLModel.load(contentsOf: parts.appending(path: "Decoder.mlmodelc"), configuration: configuration(.cpuOnly)),
    joint: try await MLModel.load(contentsOf: parts.appending(path: "JointDecisionv3.mlmodelc"), configuration: configuration(.cpuOnly)),
    vocabulary: Dictionary(uniqueKeysWithValues: vocabulary.map { (Int($0)!, $1) }))

// The first call prepares buffers, so it is shown apart.
for window in parakeet.windows {
    let noise = (0..<window.seconds * sampleRate).map { Float(sin(Double($0) / 9)) / 50 }
    var times: [Duration] = []
    for _ in 0..<6 {
        parakeet.timings = Timings()
        _ = try parakeet.encode(noise[...], window: window)
        times.append(parakeet.timings.encoder)
    }
    print("\(window.seconds) s encoder: first \(seconds(times[0])), then \(seconds(times.dropFirst().sorted()[2]))")
}
print("Memory now \(Int(footprint().now)) MB, at most \(Int(footprint().peak)) MB")

if arguments.count >= 7 {
    let folder = URL(filePath: arguments[5])
    let shard = arguments.count > 7 ? arguments[7].split(separator: "/").map { Int($0)! } : [0, 1]
    let names = try String(contentsOf: folder.appending(path: "list.tsv"), encoding: .utf8)
        .split(separator: "\n").dropFirst().map { String($0.prefix { $0 != "\t" }) }
    var output = "", audioSeconds = 0.0
    parakeet.timings = Timings()
    let total = try clock.measure {
        for (index, name) in names.enumerated() where index % shard[1] == shard[0] {
            try autoreleasepool {
                let audio = try samples(of: folder.appending(path: name))
                audioSeconds += Double(audio.count) / Double(sampleRate)
                let text = try parakeet.transcribe(audio)
                output += "\(name)\t\(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))\n"
            }
        }
    }
    try output.write(to: URL(filePath: arguments[6]), atomically: true, encoding: .utf8)
    let times = parakeet.timings
    print("\(String(format: "%.1f", audioSeconds / 60)) minutes in \(seconds(total)): preprocessor \(seconds(times.preprocessor)), "
        + "encoder \(seconds(times.encoder)), decoding \(seconds(times.decoding))")
    print("Memory at most \(Int(footprint().peak)) MB")
}
