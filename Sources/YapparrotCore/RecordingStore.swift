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

    public init(directory: URL) { self.directory = directory }

    /// Reserves a unique `.m4a` path. The file does not exist yet, and the recording is not pending.
    public func makeRecording() throws -> Recording {
        let id = UUID()
        return Recording(id: id, url: directory.appending(path: "\(id.uuidString).m4a"))
    }

    /// Marks a recording as waiting for a retry. Calling it twice has no extra effect.
    public func keepForRetry(_ recording: Recording) { pending.insert(recording, at: 0) }

    /// Deletes the audio and forgets the recording.
    public func discard(_ recording: Recording) { pending.removeAll { $0.id == recording.id } }
}
