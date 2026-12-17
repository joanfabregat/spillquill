import Foundation
@testable import SpillQuillCore

/// A new directory that is deleted with this object.
final class TemporaryDirectory: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "spillquill-tests-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    var contents: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
    }

    func file(_ name: String, _ contents: Data = Data("audio".utf8)) throws -> URL {
        let file = url.appending(path: name)
        try contents.write(to: file)
        return file
    }
}

/// Preferences in a temporary directory. A named suite would leave an empty file in ~/Library/Preferences.
final class TemporaryDefaults {
    let defaults: UserDefaults
    private let directory: TemporaryDirectory
    private let name: String

    init() throws {
        directory = try TemporaryDirectory()
        name = directory.url.appending(path: "settings").path
        defaults = UserDefaults(suiteName: name)!
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
    }
}

struct FakeKeyStore: APIKeyStoring {
    var key: String? = "test-key"

    func read() throws -> String? { key }
    func save(_ key: String) throws {}
    func delete() throws {}
}

struct FakeTranscriber: Transcribing {
    let result: @Sendable () async throws -> String

    func transcribe(fileAt url: URL, options: TranscriptionOptions) async throws -> String {
        try await result()
    }
}

func permissions(of url: URL) throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
}
