import Foundation

public struct Job: Codable, Sendable, Identifiable, Equatable {
    public enum Source: String, Codable, Sendable {
        case recording, shared
    }

    public enum State: Codable, Sendable, Equatable {
        case waiting
        case uploading
        /// The text is back but not yet saved as a transcript.
        case transcribed
        case failed(Failure)
    }

    public let id: UUID
    public let createdAt: Date
    public let source: Source
    /// Name of a shared file without its extension.
    public var title: String?
    public let audioFileName: String
    public var state: State
    public var attempts: Int
    /// Name of the pipeline that owns the upload.
    public var owner: String?
}

/// Audio that still has to be transcribed. Every job is a folder in the
/// app group, so the app and its extensions see the same queue.
public struct JobQueue: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    @discardableResult
    public func add(
        audio: URL,
        source: Job.Source,
        title: String? = nil,
        metadata: Metadata = Metadata(),
        createdAt: Date = Date(),
        move: Bool = false
    ) throws -> Job {
        let ext = audio.pathExtension.isEmpty ? "bin" : audio.pathExtension.lowercased()
        let job = Job(
            id: UUID(), createdAt: createdAt, source: source, title: title,
            audioFileName: "audio.\(ext)", state: .waiting, attempts: 0, owner: nil
        )
        let folder = folder(job.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            if move {
                try FileManager.default.moveItem(at: audio, to: audioURL(for: job))
            } else {
                try FileManager.default.copyItem(at: audio, to: audioURL(for: job))
            }
            try update(job)
            if !metadata.isEmpty { try setMetadata(metadata, for: job) }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return job
    }

    public func jobs() -> [Job] {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil
        )) ?? []
        return folders
            .compactMap { UUID(uuidString: $0.lastPathComponent) }
            .compactMap(job)
            .sorted { $0.createdAt < $1.createdAt }
    }

    public func job(_ id: UUID) -> Job? {
        guard let data = try? Data(contentsOf: folder(id).appending(path: "job.json")) else { return nil }
        return try? JSONDecoder().decode(Job.self, from: data)
    }

    public func update(_ job: Job) throws {
        let data = try JSONEncoder().encode(job)
        try data.write(to: folder(job.id).appending(path: "job.json"), options: .atomic)
    }

    public func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(id))
    }

    public func audioURL(for job: Job) -> URL {
        folder(job.id).appending(path: job.audioFileName)
    }

    func bodyURL(for job: Job) -> URL {
        folder(job.id).appending(path: "body.multipart")
    }

    /// Contact and tags for the transcript this job will become. They live
    /// in their own file, so setting them never collides with the pipeline
    /// updating the job's state.
    public func setMetadata(_ metadata: Metadata, for job: Job) throws {
        let data = try JSONEncoder().encode(metadata)
        try data.write(to: folder(job.id).appending(path: "metadata.json"), options: .atomic)
    }

    public func metadata(for job: Job) -> Metadata {
        guard let data = try? Data(contentsOf: folder(job.id).appending(path: "metadata.json")) else {
            return Metadata()
        }
        return (try? JSONDecoder().decode(Metadata.self, from: data)) ?? Metadata()
    }

    func storeTranscript(_ text: String, for job: Job) throws {
        try Data(text.utf8).write(to: folder(job.id).appending(path: "transcript.txt"), options: .atomic)
    }

    func transcript(for job: Job) throws -> String {
        try String(contentsOf: folder(job.id).appending(path: "transcript.txt"), encoding: .utf8)
    }

    private func folder(_ id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }
}
