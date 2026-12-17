import AVFoundation
import Foundation

/// An Azure region that offers MAI-Transcribe. Most regions do not.
public struct MicrosoftRegion: Identifiable, Equatable, Sendable {
    /// What Azure calls it, such as "westeurope". Also accepted as an endpoint.
    public let id: String
    public let name: String

    public static let all = [
        MicrosoftRegion(id: "northeurope", name: "North Europe (Ireland)"),
        MicrosoftRegion(id: "swedencentral", name: "Sweden Central"),
        MicrosoftRegion(id: "westeurope", name: "West Europe (Netherlands)"),
        MicrosoftRegion(id: "centralus", name: "Central US (Iowa)"),
        MicrosoftRegion(id: "eastus", name: "East US (Virginia)"),
        MicrosoftRegion(id: "westus", name: "West US (California)"),
        MicrosoftRegion(id: "westus2", name: "West US 2 (Washington)"),
        MicrosoftRegion(id: "centralindia", name: "Central India (Pune)"),
        MicrosoftRegion(id: "southeastasia", name: "Southeast Asia (Singapore)"),
    ]
}

/// Microsoft's MAI-Transcribe, in the user's own Azure Speech resource.
public struct MicrosoftTranscriber: Transcribing {
    /// Microsoft's limit for one file.
    static let maximumFileSize = 250_000_000

    private let connection: VendorConnection
    private let endpoint: @Sendable () async -> String

    /// The endpoint is asked for each time, because the user can change it.
    public init(keyStore: any APIKeyStoring, endpoint: @escaping @Sendable () async -> String) {
        self.init(connection: VendorConnection(keyStore: keyStore), endpoint: endpoint)
    }

    init(connection: VendorConnection, endpoint: @escaping @Sendable () async -> String) {
        self.connection = connection
        self.endpoint = endpoint
    }

    public func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        try Task.checkCancellation()
        let key = try connection.usableKey()
        guard let address = await Self.address(from: endpoint()) else { throw TranscriptionError.invalidEndpoint }
        _ = try VendorConnection.fileSize(of: url, limit: Self.maximumFileSize)

        // Microsoft does not list the recorder's own format.
        let isWAV = url.pathExtension.lowercased() == "wav"
        let audio = isWAV ? url : connection.temporaryFile("audio").appendingPathExtension("flac")
        defer { if !isWAV { try? FileManager.default.removeItem(at: audio) } }
        if !isWAV { try Self.convert(url, toFLAC: audio) }
        let size = try VendorConnection.fileSize(of: audio, limit: Self.maximumFileSize)

        var form = MultipartForm()
        form.audioField = "audio"
        form.fields.append(("definition", try Self.definition(options)))
        let (data, status) = try await connection.post(
            address, headers: ["Ocp-Apim-Subscription-Key": key, "Content-Type": form.contentType], audioSize: size
        ) { try form.write(audioAt: audio, to: $0) }

        try VendorConnection.check(status)
        struct Answer: Decodable {
            struct Phrase: Decodable { let text: String }
            let combinedPhrases: [Phrase]
        }
        let phrases = try? JSONDecoder().decode(Answer.self, from: data).combinedPhrases
        return try VendorConnection.speech(phrases?.map(\.text).joined(separator: " "))
    }

    public static func test(key: String, endpoint: String) async throws {
        try await test(
            key: key, endpoint: endpoint, session: VendorConnection.privateSession,
            temporaryDirectory: FileManager.default.temporaryDirectory
        )
    }

    static func test(key: String, endpoint: String, session: URLSession, temporaryDirectory: URL) async throws {
        try await VendorConnection.test(key: key, session: session, temporaryDirectory: temporaryDirectory) {
            MicrosoftTranscriber(connection: $0, endpoint: { endpoint })
        }
    }

    /// Accepts the endpoint that Azure shows, or just a region such as "westeurope". Returns nil for any address
    /// that is not Microsoft's, because the key and the recording are sent there.
    public static func address(from endpoint: String) -> URL? {
        let text = endpoint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let host: String
        if !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
            host = "\(text).api.cognitive.microsoft.com"
        } else {
            let components = URLComponents(string: text.contains("://") ? text : "https://\(text)")
            guard let components, components.scheme == "https", components.user == nil, components.port == nil,
                  let typed = components.host else { return nil }
            host = typed
        }
        let allowed = [".cognitiveservices.azure.com", ".api.cognitive.microsoft.com", ".services.ai.azure.com"]
        guard allowed.contains(where: host.hasSuffix) else { return nil }
        return URL(string: "https://\(host)/speechtotext/transcriptions:transcribe?api-version=2025-10-15")
    }

    private static func definition(_ options: TranscriptionOptions) throws -> String {
        struct Definition: Encodable {
            struct Mode: Encodable {
                struct Options: Encodable { let transcribeStyle = "clean" }
                let enabled = true
                let model = "MAI-Transcribe-2.5"
                /// Leaves out "um" and false starts.
                let modelOptions = Options()
            }
            struct Phrases: Encodable { let phrases: [String] }
            let enhancedMode = Mode()
            let locales: [String]?
            let phraseList: Phrases?
        }
        let definition = Definition(
            // Microsoft takes one language at most, and then hears nothing else.
            locales: options.languages.count == 1 ? options.languages : nil,
            phraseList: options.keywords.isEmpty ? nil : .init(phrases: options.keywords)
        )
        return String(decoding: try JSONEncoder().encode(definition), as: UTF8.self)
    }

    static func convert(_ source: URL, toFLAC destination: URL) throws {
        do {
            let input = try AVAudioFile(forReading: source)
            let format = input.processingFormat
            try PrivateFiles.createFile(destination)
            let output = try AVAudioFile(forWriting: destination, settings: [
                AVFormatIDKey: Int(kAudioFormatFLAC),
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVEncoderBitDepthHintKey: 16,
            ])
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16) else {
                throw TranscriptionError.unreadableRecording
            }
            while input.framePosition < input.length {
                try Task.checkCancellation()
                try input.read(into: buffer)
                if buffer.frameLength == 0 { break }
                try output.write(from: buffer)
            }
        } catch let error as CancellationError {
            throw error
        } catch {
            throw TranscriptionError.unreadableRecording
        }
    }
}
