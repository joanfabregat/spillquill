import CryptoKit
import Foundation

/// What to download, and from where. The checksums make sure that it is exactly the model we tested.
public struct ModelSource: Codable, Equatable, Sendable {
    public struct File: Codable, Equatable, Sendable {
        /// Such as "Encoder.mlmodelc/weights/weight.bin".
        public var path: String
        public var size: Int64
        public var sha256: String

        public init(path: String, size: Int64, sha256: String) {
            (self.path, self.size, self.sha256) = (path, size, sha256)
        }
    }

    /// The folder that has the files.
    public var folder: URL
    public var files: [File]

    public init(folder: URL, files: [File]) { (self.folder, self.files) = (folder, files) }

    public var size: Int64 { files.reduce(0) { $0 + $1.size } }
}

/// The model on this device's disk.
public struct ModelStore: Sendable {
    public typealias Fetch = @Sendable (URL, @escaping @Sendable (Int64) -> Void) async throws -> URL

    public let folder: URL
    let source: ModelSource
    /// Downloads to a temporary file, and says how many bytes there are so far. Replaced in tests.
    var fetch: Fetch

    public static let online: Fetch = { try await Download.file($0, progress: $1) }

    public init(folder: URL, source: ModelSource, fetch: @escaping Fetch = online) {
        (self.folder, self.source, self.fetch) = (folder, source, fetch)
    }

    public var isComplete: Bool { source.files.allSatisfy(isThere) }

    /// Creates the folder, and keeps it out of the user's backups: the model can always be downloaded again.
    public func createFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = folder
        try? excluded.setResourceValues(values)
    }

    /// Downloads what is missing, so that an interrupted download goes on with the next file.
    public func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        var done: Int64 = 0
        for file in source.files {
            if !isThere(file) {
                try Task.checkCancellation()
                let before = done, total = Double(source.size)
                let received = try await fetch(source.folder.appending(path: file.path)) { progress(Double(before + $0) / total) }
                defer { try? FileManager.default.removeItem(at: received) }
                guard try Self.checksum(of: received) == file.sha256 else { throw CocoaError(.fileReadCorruptFile) }
                let place = folder.appending(path: file.path)
                try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
                // Left over from a download that broke off, or from another version.
                try? FileManager.default.removeItem(at: place)
                try FileManager.default.moveItem(at: received, to: place)
            }
            done += file.size
            progress(Double(done) / Double(source.size))
        }
    }

    public func delete() throws {
        do { try FileManager.default.removeItem(at: folder) } catch CocoaError.fileNoSuchFile {}
    }

    private func isThere(_ file: ModelSource.File) -> Bool {
        let values = try? FileManager.default.attributesOfItem(atPath: folder.appending(path: file.path).path(percentEncoded: false))
        return values?[.size] as? Int64 == file.size
    }

    static func checksum(of url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let part = try file.read(upToCount: 1 << 22), !part.isEmpty { hash.update(data: part) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

private final class Download: NSObject, URLSessionDownloadDelegate {
    private let progress: @Sendable (Int64) -> Void

    private init(_ progress: @escaping @Sendable (Int64) -> Void) { self.progress = progress }

    static func file(_ url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        // Without a cache: the files are far too large for it.
        let session = URLSession(configuration: .ephemeral, delegate: Download(progress), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: file)
            throw URLError(.badServerResponse)
        }
        return file
    }

    func urlSession(
        _: URLSession, downloadTask _: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten written: Int64,
        totalBytesExpectedToWrite _: Int64
    ) { progress(written) }

    func urlSession(_: URLSession, downloadTask _: URLSessionDownloadTask, didFinishDownloadingTo _: URL) {}
}
