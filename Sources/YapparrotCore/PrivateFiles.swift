import Foundation

/// Files and folders that only the current user can open.
enum PrivateFiles {
    static func createDirectory(_ url: URL) throws {
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: permissions)
        // The directory may have existed already, with other permissions.
        try FileManager.default.setAttributes(permissions, ofItemAtPath: url.path)
    }

    static func createFile(_ url: URL, contents: Data = Data()) throws {
        let created = FileManager.default.createFile(
            atPath: url.path, contents: contents, attributes: [.posixPermissions: 0o600]
        )
        guard created else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Replaces the file in one step, so that a crash leaves either the old or the new contents.
    static func replace(_ url: URL, with contents: Data) throws {
        // A fixed name, so that a file left by a crash is overwritten the next time.
        let temporary = temporaryURL(for: url)
        do {
            try createFile(temporary, contents: contents)
            guard rename(temporary.path, url.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    /// Succeeds when there is nothing to delete. Also deletes what an interrupted `replace` left.
    static func delete(_ url: URL) throws {
        for url in [temporaryURL(for: url), url] {
            do {
                try FileManager.default.removeItem(at: url)
            } catch CocoaError.fileNoSuchFile {}
        }
    }

    private static func temporaryURL(for url: URL) -> URL {
        url.appendingPathExtension("tmp")
    }
}
