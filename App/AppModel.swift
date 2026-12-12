import MurmurKit
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    static let uploadSession = "\(AppGroup.base).upload"

    let recorder = Recorder()
    private(set) var jobs: [Job] = []
    private(set) var transcripts: [Transcript] = []
    /// Contact and tags of every transcript, read from the files.
    private(set) var metadata: [URL: Metadata] = [:] {
        didSet {
            knownTags = metadata.values.tagsByUse
            contacts = metadata.values.contacts
        }
    }
    /// Tags in use, the most used first.
    private(set) var knownTags: [String] = []
    private(set) var contacts: [String] = []
    var filter: Filter?
    /// False until the transcripts were listed once, so the empty state
    /// does not flash at launch.
    private(set) var isLoaded = false
    var notice: String?

    private let queue = AppGroup.queue
    private var pipelines: [String: Pipeline] = [:]
    private var refreshes = 0
    /// When the files behind `metadata` were last changed, to read only
    /// what is new.
    private var stamps: [URL: Date] = [:]

    enum Filter: Hashable {
        case contact(String)
        case tag(String)
    }

    /// The transcripts the list shows: all of them, or those the filter keeps.
    var visibleTranscripts: [Transcript] {
        switch filter {
        case nil:
            transcripts
        case .contact(let name):
            transcripts.filter { metadata[$0.url]?.contact == name }
        case .tag(let tag):
            transcripts.filter { metadata[$0.url]?.has(tag: tag) == true }
        }
    }

    func metadata(for transcript: Transcript) -> Metadata {
        metadata[transcript.url] ?? Metadata()
    }

    func setMetadata(_ new: Metadata, for transcript: Transcript) {
        guard new != metadata(for: transcript) else { return }
        metadata[transcript.url] = new
        stamps[transcript.url] = nil
        dropStaleFilter()
        Task {
            let error = await Files.run { () -> String? in
                guard let store = AppGroup.transcriptStore() else { return "iCloud Drive is not available." }
                do {
                    try store.setMetadata(new, for: transcript)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }
            if let error {
                notice = "The change could not be saved: \(error)"
                refresh()
            }
        }
    }

    private init() {
        RecordingBridge.setRecording = { [weak self] recording in
            try await self?.setRecording(recording)
        }
        recorder.onInterruption = { [weak self] in
            Task { await self?.finishRecording() }
        }
        recorder.cleanUpAfterLaunch()
        refresh()
    }

    /// The pipeline for a background session. The share extension has its
    /// own session, and iOS hands its results to the app when the extension
    /// is gone by the time an upload finishes.
    func pipeline(for identifier: String) -> Pipeline {
        if let pipeline = pipelines[identifier] { return pipeline }
        let pipeline = Pipeline(
            name: identifier,
            configuration: Pipeline.backgroundConfiguration(
                identifier: identifier, appGroup: AppGroup.identifier
            ),
            queue: queue,
            server: { Settings().server },
            store: { AppGroup.transcriptStore() }
        )
        pipeline.onEvent { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        pipelines[identifier] = pipeline
        return pipeline
    }

    private var pipeline: Pipeline { pipeline(for: Self.uploadSession) }

    func setRecording(_ recording: Bool) async throws {
        if recording {
            try await recorder.start()
        } else {
            await finishRecording()
        }
    }

    func toggleRecording() {
        Task {
            do {
                try await setRecording(!recorder.isRecording)
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    /// Called whenever the app comes to the front.
    func activate() {
        refresh()
        Task {
            await pipeline.resume()
            refresh()
        }
    }

    func retry(_ job: Job) {
        Task {
            await pipeline.retry(job)
            refresh()
        }
    }

    func delete(_ job: Job) {
        Task {
            await pipeline.delete(job)
            refresh()
        }
    }

    func delete(_ transcript: Transcript) {
        transcripts.removeAll { $0 == transcript }
        Task {
            let error = await Files.run { () -> String? in
                guard let store = AppGroup.transcriptStore() else { return "iCloud Drive is not available." }
                do {
                    try store.delete(transcript)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }
            if let error {
                notice = "The transcript could not be deleted: \(error)"
            }
            refresh()
        }
    }

    func refresh() {
        jobs = queue.jobs()
        refreshes += 1
        let current = refreshes
        let stamps = stamps
        Task {
            let listing = await Files.run { () -> Listing in
                guard let store = AppGroup.transcriptStore() else { return Listing() }
                var listing = Listing(transcripts: store.list())
                for transcript in listing.transcripts {
                    let modified = try? transcript.url.resourceValues(forKeys: [.contentModificationDateKey])
                        .contentModificationDate
                    guard let modified, stamps[transcript.url] != modified,
                          let read = try? store.read(transcript)
                    else { continue }
                    listing.changed[transcript.url] = (modified, read.metadata)
                }
                return listing
            }
            // A listing that was overtaken by a newer one is out of date.
            guard current == refreshes else { return }
            transcripts = listing.transcripts
            let present = Set(listing.transcripts.map(\.url))
            var metadata = metadata.filter { present.contains($0.key) }
            self.stamps = self.stamps.filter { present.contains($0.key) }
            for (url, change) in listing.changed {
                metadata[url] = change.metadata
                self.stamps[url] = change.modified
            }
            self.metadata = metadata
            dropStaleFilter()
            isLoaded = true
        }
    }

    private struct Listing: Sendable {
        var transcripts: [Transcript] = []
        var changed: [URL: (modified: Date, metadata: Metadata)] = [:]
    }

    /// A filter for a contact or tag that no transcript has any more would
    /// show an empty list with no way out.
    private func dropStaleFilter() {
        switch filter {
        case .contact(let name) where !contacts.contains(name):
            filter = nil
        case .tag(let tag) where !knownTags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }):
            filter = nil
        default:
            break
        }
    }

    /// Lets go of the share extension's session, so the extension can use
    /// it again. The app's own session stays.
    func release(_ identifier: String) {
        guard identifier != Self.uploadSession else { return }
        pipelines.removeValue(forKey: identifier)?.invalidate()
    }

    private func finishRecording() async {
        guard let recording = await recorder.stop() else { return }
        enqueue(recording.url, startedAt: recording.startedAt)
        refresh()
    }

    private func enqueue(_ audio: URL, startedAt: Date) {
        do {
            let job = try queue.add(audio: audio, source: .recording, createdAt: startedAt, move: true)
            pipeline.submit(job)
        } catch {
            notice = "The recording could not be queued: \(error.localizedDescription)"
        }
    }

    private func handle(_ event: Pipeline.Event) {
        if case .nothingHeard = event {
            notice = "There was no speech in that recording."
        }
        refresh()
    }
}

/// File access can block while iCloud downloads something, so it stays off
/// the threads Swift's tasks share.
enum Files {
    private static let queue = DispatchQueue(label: "murmur.files", attributes: .concurrent)

    static func run<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }
}
