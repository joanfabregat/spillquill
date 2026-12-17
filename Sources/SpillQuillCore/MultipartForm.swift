import Foundation

/// Builds a form upload on disk, so that a long recording is never held in memory.
struct MultipartForm {
    let boundary = "spillquill-\(UUID().uuidString)"
    var fields: [(name: String, value: String)] = []
    var audioField = "file"

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    /// Writes the fields, then the audio, to a new file that only the current user can open.
    func write(audioAt audio: URL, to destination: URL) throws {
        let input = try FileHandle(forReadingFrom: audio)
        defer { try? input.close() }
        try PrivateFiles.createFile(destination)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        for field in fields {
            try output.write(contentsOf: Data(
                "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field.name)\"\r\n\r\n\(field.value)\r\n".utf8
            ))
        }
        // Vendors use the extension to tell formats apart. The rest of the name is nobody's business.
        let (name, type) = switch audio.pathExtension.lowercased() {
        case "wav": ("wav", "audio/wav")
        case "flac": ("flac", "audio/flac")
        default: ("m4a", "audio/mp4")
        }
        try output.write(contentsOf: Data("""
            --\(boundary)\r
            Content-Disposition: form-data; name="\(audioField)"; filename="recording.\(name)"\r
            Content-Type: \(type)\r
            \r\n
            """.utf8))
        while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            try output.write(contentsOf: chunk)
        }
        try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
    }
}
