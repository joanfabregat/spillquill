// Makes the recordings for comparing speech engines, and for testing a fine-tuned Parakeet:
//
// - clean, fan, rumble, voice: the 100 behind docs/ACCURACY.md, 25 readings in four sound conditions.
// - quiet: the same readings, much softer.
// - short: messages of a few words. style: spoken forms such as "gonna".
//
// list.tsv says what a formal and a casual transcript of each one look like.
//
//     swift scripts/make-benchmark-recordings.swift [output folder]
//
// Needs the voices listed below, from System Settings > Accessibility > Read & Speak. The noise is the same on every
// run. A macOS update can change a voice, so compare engines on recordings made together.
import AVFoundation
import Foundation

struct Language {
    let code: String
    let voices: [String]
    let texts: [String]
}

let languages = [
    Language(
        code: "en", voices: ["Daniel", "Samantha", "Eddy (English (US))", "Flo (English (UK))"],
        texts: [
            "Could you check why the deployment failed last night? The Kubernetes cluster restarted twice, and the PostgreSQL migration never finished. I think the timeout is set to thirty seconds, which is far too short for a table of that size.",
            "Let's move the meeting to Thursday at a quarter past three. Please tell Margaret and Philippe that the quarterly budget is still missing two invoices, and that the supplier in Sheffield has not answered since the fourteenth.",
            "The patient reported mild chest pain and shortness of breath after climbing the stairs. Blood pressure was one hundred and forty two over eighty eight. We prescribed a low dose of bisoprolol and asked for a follow up in six weeks.",
            "Open the settings file, rename the variable to maximum retries, and add a unit test that covers an empty response. Then push the branch, but don't merge it before the review is done.",
        ]
    ),
    Language(
        code: "fr", voices: ["Thomas", "Eddy (French (France))", "Flo (French (France))"],
        texts: [
            "Est-ce que tu peux vérifier pourquoi le déploiement a échoué hier soir ? Le serveur a redémarré deux fois et la sauvegarde ne s'est jamais terminée. Je pense que le délai est beaucoup trop court pour une base de cette taille.",
            "On déplace la réunion à jeudi après-midi. Préviens Marguerite et Philippe qu'il manque encore deux factures, et que le fournisseur de Grenoble n'a pas répondu depuis le quatorze novembre.",
            "Le chauffage de la salle de bains ne fonctionne plus depuis lundi. Le plombier doit passer demain matin entre huit heures et dix heures, donc il faudrait que quelqu'un soit présent pour lui ouvrir la porte.",
        ]
    ),
]

/// Short messages, for the period at the end. Read by two voices each.
let shortMessages = [
    "en": [
        "Yes.", "No.", "Okay.", "Thanks.", "Sounds good.", "On my way.", "See you soon.", "Not yet.", "Me too.",
        "Good idea.", "I'll call you.", "Almost done.", "Really?", "Where are you?", "Are you coming?", "What time?",
        "Congratulations!", "Happy birthday!", "Yes, thank you.", "No problem.",
    ],
    "fr": [
        "Oui.", "Non.", "D'accord.", "Merci.", "Ça marche.", "J'arrive.", "À demain.", "Pas encore.", "Moi aussi.",
        "Bonne idée.", "Je t'appelle.", "C'est presque fini.", "Vraiment ?", "Tu es où ?", "Tu viens ?",
        "À quelle heure ?", "Félicitations !", "Bon anniversaire !", "Oui, merci.", "Pas de problème.",
    ],
]

/// What is said, and how a formal and a casual transcript write it. Neither changes the choice of words beyond the
/// spoken forms.
let styles: [String: [(spoken: String, formal: String, casual: String)]] = [
    "en": [
        ("I'm gonna be late, sorry.", "I am going to be late, sorry.", "I'm gonna be late, sorry"),
        ("Do you wanna grab lunch tomorrow?", "Do you want to grab lunch tomorrow?", "Do you wanna grab lunch tomorrow?"),
        ("I gotta finish this report first.", "I have got to finish this report first.", "I gotta finish this report first"),
        ("I dunno, it kinda works.", "I do not know, it kind of works.", "I dunno, it kinda works"),
        ("Yeah, we're gonna try it on Monday.", "Yes, we are going to try it on Monday.", "Yeah we're gonna try it on Monday"),
        ("Lemme check the calendar. I'll tell you tonight.", "Let me check the calendar. I will tell you tonight.", "Lemme check the calendar. I'll tell you tonight."),
        ("They're not ready, and we can't wait any longer.", "They are not ready, and we cannot wait any longer.", "They're not ready and we can't wait any longer"),
        ("It's fine, don't worry about it.", "It is fine, do not worry about it.", "It's fine, don't worry about it"),
    ],
    "fr": [
        ("J'sais pas, faut voir.", "Je ne sais pas, il faut voir.", "J'sais pas, faut voir"),
        ("T'es où ? On t'attend.", "Tu es où ? On t'attend.", "T'es où ? On t'attend."),
        ("Y a pas de souci, on fait ça demain.", "Il n'y a pas de souci, on fait ça demain.", "Y a pas de souci, on fait ça demain"),
        ("C'est pas grave, je le ferai ce soir.", "Ce n'est pas grave, je le ferai ce soir.", "C'est pas grave, je le ferai ce soir"),
        ("Ouais, t'inquiète pas.", "Oui, ne t'inquiète pas.", "Ouais t'inquiète pas"),
        ("J'ai pas eu le temps de lire ton message.", "Je n'ai pas eu le temps de lire ton message.", "J'ai pas eu le temps de lire ton message"),
        ("T'as vu le nouveau planning ?", "Tu as vu le nouveau planning ?", "T'as vu le nouveau planning ?"),
        ("Faut qu'on parle du budget. T'es libre jeudi ?", "Il faut qu'on parle du budget. Tu es libre jeudi ?", "Faut qu'on parle du budget. T'es libre jeudi ?"),
    ],
]

let sampleRate = 24_000.0

struct Failure: LocalizedError {
    let errorDescription: String?
}

/// SplitMix64. Swift's own generator cannot be given a seed.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    /// A normally distributed number, by the Box-Muller method.
    mutating func gaussian() -> Double {
        let radius = (-2 * log(1 - Double.random(in: 0..<1, using: &self))).squareRoot()
        return radius * cos(2 * .pi * Double.random(in: 0..<1, using: &self))
    }
}

func run(_ tool: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(filePath: tool)
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw Failure(errorDescription: "\(tool) \(arguments.prefix(2).joined(separator: " ")) failed.")
    }
}

/// `say` reads with the default voice when it does not know the one it was given, so the voices are checked first.
func missingVoices() throws -> [String] {
    let installed = Set(AVSpeechSynthesisVoice.speechVoices().map(\.name))
    return languages.flatMap(\.voices).filter { voice in
        // "Eddy (English (US))" is how `say` tells the languages of one voice apart.
        !installed.contains(voice) && !installed.contains(String(voice.prefix { $0 != "(" }).trimmingCharacters(in: .whitespaces))
    }
}

func read(_ url: URL) throws -> [Double] {
    let file = try AVAudioFile(forReading: url)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
    else { throw Failure(errorDescription: "\(url.lastPathComponent) could not be read.") }
    try file.read(into: buffer)
    return (0..<Int(buffer.frameLength)).map { Double(buffer.floatChannelData![0][$0]) }
}

/// 16-bit mono WAV.
func write(_ samples: [Double], to url: URL) throws {
    var data = Data()
    func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    let size = UInt32(samples.count * 2), rate = UInt32(sampleRate)
    data += Data("RIFF".utf8); add(36 + size); data += Data("WAVEfmt ".utf8)
    add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(rate); add(rate * 2); add(UInt16(2)); add(UInt16(16))
    data += Data("data".utf8); add(size)
    for sample in samples { add(Int16(max(-32_768, min(32_767, sample * 32_768)))) }
    try data.write(to: url)
}

func loudness(_ samples: [Double]) -> Double {
    (samples.reduce(0) { $0 + $1 * $1 } / Double(samples.count)).squareRoot()
}

/// Adds `noise`, repeated as needed, at `decibels` below the speech.
func mix(_ speech: [Double], _ noise: [Double], decibels: Double) -> [Double] {
    let gain = loudness(speech) / pow(10, decibels / 20) / loudness(noise)
    return speech.enumerated().map { $1 + gain * noise[$0 % noise.count] }
}

struct Reading {
    let name: String, set: String, language: String, voice: String
    let spoken: String, formal: String, casual: String
}

func allReadings() -> [Reading] {
    var readings: [Reading] = []
    for language in languages {
        for (textIndex, text) in language.texts.enumerated() {
            for (voiceIndex, voice) in language.voices.enumerated() {
                readings.append(Reading(
                    name: "\(language.code)\(textIndex)\(voiceIndex)", set: "main", language: language.code,
                    voice: voice, spoken: text, formal: text, casual: text
                ))
            }
        }
    }
    for language in languages {
        for (voiceIndex, voice) in language.voices.prefix(2).enumerated() {
            for (index, text) in shortMessages[language.code]!.enumerated() {
                readings.append(Reading(
                    name: "short-\(language.code)\(index)-\(voiceIndex)", set: "short", language: language.code,
                    voice: voice, spoken: text, formal: text, casual: text.hasSuffix(".") ? String(text.dropLast()) : text
                ))
            }
            for (index, text) in styles[language.code]!.enumerated() {
                readings.append(Reading(
                    name: "style-\(language.code)\(index)-\(voiceIndex)", set: "style", language: language.code,
                    voice: voice, spoken: text.spoken, formal: text.formal, casual: text.casual
                ))
            }
        }
    }
    return readings
}

/// Reads everything aloud into memory, several at a time.
func speak(_ readings: [Reading], in folder: URL) throws -> [[Double]] {
    var spoken = [Result<[Double], any Error>?](repeating: nil, count: readings.count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: readings.count) { index in
        let reading = readings[index]
        let speech = folder.appending(path: "\(reading.name).aiff"), wave = folder.appending(path: "\(reading.name).wav")
        let result = Result {
            try run("/usr/bin/say", ["-v", reading.voice, "-o", speech.path, reading.spoken])
            try run("/usr/bin/afconvert", [
                "-f", "WAVE", "-d", "LEI16@\(Int(sampleRate))", "-c", "1", speech.path, wave.path,
            ])
            return try read(wave)
        }
        lock.withLock { spoken[index] = result }
    }
    return try spoken.map { try $0!.get() }
}

func makeRecordings(in folder: URL) throws {
    let missing = try missingVoices()
    guard missing.isEmpty else {
        throw Failure(errorDescription: "Install these voices first: \(missing.joined(separator: ", ")).")
    }
    let files = FileManager.default
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let temporary = files.temporaryDirectory.appending(path: UUID().uuidString)
    try files.createDirectory(at: temporary, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: temporary) }

    let readings = allReadings()
    let speech = try speak(readings, in: temporary)
    let mainCount = readings.count { $0.set == "main" }
    var generator = SeededGenerator(state: 9)
    var list = "file\tset\tlanguage\tformal\tcasual\n"
    var count = 0, length = 0

    func save(_ samples: [Double], _ reading: Reading, set: String, suffix: String = "") throws {
        let file = "\(reading.name)\(suffix).wav"
        try write(samples, to: folder.appending(path: file))
        list += [file, set, reading.language, reading.formal, reading.casual].joined(separator: "\t") + "\n"
        count += 1
        length += samples.count
    }

    for (index, reading) in readings.enumerated() {
        let samples = speech[index]
        guard reading.set == "main" else {
            try save(samples, reading, set: reading.set)
            continue
        }
        /// Noise in which high tones are weaker. The closer `smoothing` is to 1, the lower it sounds.
        func noise(smoothing: Double) -> [Double] {
            var level = 0.0
            return samples.map { _ in
                level = smoothing * level + generator.gaussian()
                return level
            }
        }
        let otherVoice = speech[(index * 7 + 3) % mainCount]
        try save(samples, reading, set: "clean", suffix: "-clean")
        try save(mix(samples, noise(smoothing: 0.85), decibels: 12), reading, set: "fan", suffix: "-fan")
        try save(mix(samples, noise(smoothing: 0.97), decibels: 6), reading, set: "rumble", suffix: "-rumble")
        try save(mix(samples, otherVoice, decibels: 12), reading, set: "voice", suffix: "-voice")
        // Speech 24 dB softer over a faint, steady hiss, as with a microphone that is far away. Not a whisper.
        let hiss = noise(smoothing: 0)
        try save(mix(samples, hiss, decibels: 15).map { $0 * 0.06 }, reading, set: "quiet", suffix: "-quiet")
    }
    try Data(list.utf8).write(to: folder.appending(path: "list.tsv"))
    print("\(count) recordings, \(String(format: "%.1f", Double(length) / sampleRate / 60)) minutes, in \(folder.path)")
}

do {
    let folder = CommandLine.arguments.dropFirst().first ?? "build/benchmark"
    try makeRecordings(in: URL(filePath: folder))
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
