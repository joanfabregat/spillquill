// The list of versions is only made for the GitHub edition, and the tool it needs comes with Sparkle.
#if FullEdition
import CryptoKit
import Foundation
import Testing

/// Runs scripts/appcast.sh with a key that only exists during the test, and a stand-in for the app.
/// The app is in a .zip, because making a disk image takes seconds.
struct AppcastTests {
    private static let repository = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private let directory = TemporaryDirectory()
    private let key = Curve25519.Signing.PrivateKey()
    private var feed: URL { directory.url.appending(path: "appcast.xml") }

    init() throws {
        try FileManager.default.createDirectory(at: directory.url, withIntermediateDirectories: true)
        let empty = """
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
            <channel><title>SpillQuill</title></channel></rss>
            """
        try Data(empty.utf8).write(to: feed)
    }

    private func run(_ executable: URL, _ arguments: [String], environment: [String: String] = [:]) throws -> Int32 {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    private func makeArchive(version: String, build: Int) throws -> URL {
        let folder = directory.url.appending(path: version)
        let contents = folder.appending(path: "SpillQuill.app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "com.example.test", "CFBundleName": "SpillQuill", "CFBundleVersion": "\(build)",
            "CFBundleShortVersionString": version, "LSMinimumSystemVersion": "15.0",
            "SUPublicEDKey": key.publicKey.rawRepresentation.base64EncodedString(),
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        let archive = directory.url.appending(path: "\(version).zip")
        #expect(try run(URL(filePath: "/usr/bin/ditto"), ["-c", "-k", folder.path, archive.path]) == 0)
        return archive
    }

    /// Adds a version to the feed, as a release does.
    private func release(
        _ version: String, build: Int, notes: String = "", key: Curve25519.Signing.PrivateKey? = nil
    ) throws -> Int32 {
        let notesFile = directory.url.appending(path: "notes.md")
        try Data(notes.utf8).write(to: notesFile)
        return try run(
            Self.repository.appending(path: "scripts/appcast.sh"), [version, notesFile.path],
            environment: [
                "SPARKLE_PRIVATE_KEY": (key ?? self.key).rawRepresentation.base64EncodedString(),
                "SPILLQUILL_IMAGE": try makeArchive(version: version, build: build).path,
                "SPILLQUILL_FEED_URL": feed.absoluteString, "SPILLQUILL_APPCAST": feed.path,
            ]
        )
    }

    private func items() throws -> [XMLElement] {
        try XMLDocument(contentsOf: feed).nodes(forXPath: "/rss/channel/item").compactMap { $0 as? XMLElement }
    }

    private func versions() throws -> [String] {
        try items().compactMap { $0.elements(forName: "sparkle:shortVersionString").first?.stringValue }
    }

    @Test func announcesASignedVersionWithItsNotes() throws {
        let notes = "- Faster & <b>better</b>\n- Ends a block: ]]> and \"quotes\""
        #expect(try release("0.2.0", build: 7, notes: notes) == 0)
        let item = try #require(try items().first)
        #expect(item.elements(forName: "sparkle:version").first?.stringValue == "7")
        #expect(item.elements(forName: "sparkle:channel").isEmpty)
        #expect(item.elements(forName: "sparkle:minimumSystemVersion").first?.stringValue == "15.0")
        let description = try #require(item.elements(forName: "description").first)
        #expect(description.stringValue == notes)
        #expect(description.attribute(forName: "sparkle:format")?.stringValue == "markdown")

        let enclosure = try #require(item.elements(forName: "enclosure").first)
        #expect(
            enclosure.attribute(forName: "url")?.stringValue
                == "https://github.com/joanfabregat/spillquill/releases/download/v0.2.0/SpillQuill-0.2.0.zip"
        )
        let archive = try Data(contentsOf: directory.url.appending(path: "0.2.0.zip"))
        #expect(enclosure.attribute(forName: "length")?.stringValue == "\(archive.count)")
        let signature = try #require(enclosure.attribute(forName: "sparkle:edSignature")?.stringValue)
        #expect(key.publicKey.isValidSignature(try #require(Data(base64Encoded: signature)), for: archive))
    }

    @Test func keepsTheNewestStableVersionAndTheNewestBeta() throws {
        #expect(try release("0.1.0", build: 2) == 0)
        #expect(try release("0.2.0-beta.2", build: 4) == 0)
        #expect(try versions() == ["0.2.0-beta.2", "0.1.0"])
        #expect(try items().map { $0.elements(forName: "sparkle:channel").first?.stringValue } == ["beta", nil])

        // Building an older release again does not bring it back.
        #expect(try release("0.2.0-beta.1", build: 3) == 0)
        #expect(try versions() == ["0.2.0-beta.2", "0.1.0"])

        #expect(try release("0.2.0", build: 5) == 0)
        #expect(try versions() == ["0.2.0", "0.2.0-beta.2"])
    }

    @Test func refusesAKeyThatDoesNotBelongToTheApp() throws {
        let before = try Data(contentsOf: feed)
        #expect(try release("0.2.0", build: 7, key: Curve25519.Signing.PrivateKey()) != 0)
        #expect(try Data(contentsOf: feed) == before)
    }
}

#endif
