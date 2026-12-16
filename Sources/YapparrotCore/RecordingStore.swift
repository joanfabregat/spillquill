import Foundation
import Observation

/// Owns the audio files. A recording stays on disk until it is transcribed or discarded.
@MainActor
@Observable
public final class RecordingStore {
    /// Recordings whose transcription failed or never finished, newest first.
    /// Includes files left over from an earlier run.
    public private(set) var pending: [Recording] = []

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
        // If this fails, `makeRecording` tries again and reports the problem.
        try? PrivateFiles.createDirectory(directory)
        pending = Self.leftovers(in: directory)
    }

    /// Reserves a unique `.m4a` path. The file does not exist yet, and the recording is not pending.
    public func makeRecording() throws -> Recording {
        try PrivateFiles.createDirectory(directory)
        let id = UUID()
        return Recording(id: id, url: directory.appending(path: "\(id.uuidString).m4a"))
    }

    /// Marks a recording as waiting for a retry. Calling it twice has no extra effect.
    public func keepForRetry(_ recording: Recording) {
        guard !pending.contains(where: { $0.id == recording.id }),
              FileManager.default.fileExists(atPath: recording.url.path) else { return }
        pending = (pending + [recording]).sorted { $0.createdAt > $1.createdAt }
    }

    /// Deletes the audio and forgets the recording.
    public func discard(_ recording: Recording) {
        try? FileManager.default.removeItem(at: recording.url)
        pending.removeAll { $0.id == recording.id }
    }

    private static func leftovers(in directory: URL) -> [Recording] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.compactMap { name -> Recording? in
            let url = directory.appending(path: name)
            // Anything without a name from `makeRecording` is not ours to send or delete.
            guard url.pathExtension == "m4a", let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular else { return nil }
            guard let size = attributes[.size] as? Int, size > 0 else {
                try? FileManager.default.removeItem(at: url)
                return nil
            }
            let date = attributes[.creationDate] as? Date ?? attributes[.modificationDate] as? Date
            return Recording(id: id, url: url, createdAt: date ?? .distantPast)
        }
        .sorted { $0.createdAt > $1.createdAt }
    }
}
