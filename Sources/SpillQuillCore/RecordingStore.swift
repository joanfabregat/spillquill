import Foundation
import Observation

/// Owns the audio files. A recording stays on disk until it is transcribed or discarded, or until nobody has
/// retried it for a while.
@MainActor
@Observable
public final class RecordingStore {
    /// Recordings whose transcription failed or never finished, newest first.
    /// Includes files left over from an earlier run.
    public private(set) var pending: [Recording] = []

    /// How long audio that could not be transcribed is kept after the last attempt.
    public static let keepsFailedFor: TimeInterval = 60 * 60

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
        // If this fails, `makeRecording` tries again and reports the problem.
        try? PrivateFiles.createDirectory(directory)
        pending = Self.leftovers(in: directory)
    }

    /// Reserves a unique path. The file does not exist yet, and the recording is not pending.
    public func makeRecording(_ format: RecordingFormat) throws -> Recording {
        try PrivateFiles.createDirectory(directory)
        let id = UUID()
        return Recording(id: id, url: directory.appending(path: "\(id.uuidString).\(format.rawValue)"))
    }

    /// Marks a recording as waiting for a retry. Calling it again only restarts its hour.
    public func keepForRetry(_ recording: Recording) {
        guard FileManager.default.fileExists(atPath: recording.url.path) else { return }
        // The file's date says when it was last used, so that it still counts after the app was closed.
        // The start of the recording would not do: a long one would be gone as soon as it failed.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: recording.url.path)
        guard !pending.contains(where: { $0.id == recording.id }) else { return }
        pending = (pending + [recording]).sorted { $0.createdAt > $1.createdAt }
    }

    /// Deletes the audio and forgets the recording.
    public func discard(_ recording: Recording) {
        try? FileManager.default.removeItem(at: recording.url)
        pending.removeAll { $0.id == recording.id }
    }

    /// Deletes the audio that nobody retried in time, among the recordings `include` accepts. Not to be called
    /// during a retry.
    public func discardExpired(now: Date, where include: (Recording) -> Bool = { _ in true }) {
        for recording in pending where include(recording) {
            let attributes = try? FileManager.default.attributesOfItem(atPath: recording.url.path)
            let lastUse = attributes?[.modificationDate] as? Date ?? recording.createdAt
            if now.timeIntervalSince(lastUse) >= Self.keepsFailedFor { discard(recording) }
        }
    }

    public func discardExpired() { discardExpired(now: Date()) }

    /// Deletes the recordings made more than `age` ago, however recently they were retried, among those `include`
    /// accepts.
    public func discard(olderThan age: TimeInterval, now: Date, where include: (Recording) -> Bool = { _ in true }) {
        for recording in pending where include(recording) && now.timeIntervalSince(recording.createdAt) >= age {
            discard(recording)
        }
    }

    private static func leftovers(in directory: URL) -> [Recording] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.compactMap { name -> Recording? in
            let url = directory.appending(path: name)
            // Anything without a name from `makeRecording` is not ours to send or delete.
            guard RecordingFormat(rawValue: url.pathExtension) != nil,
                  let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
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
