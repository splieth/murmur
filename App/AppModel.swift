import DictatorKit
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    static let uploadSession = "com.splieth.dictator.upload"

    let recorder = Recorder()
    private(set) var jobs: [Job] = []
    private(set) var transcripts: [Transcript] = []
    /// False until the transcripts were listed once, so the empty state
    /// does not flash at launch.
    private(set) var isLoaded = false
    var notice: String?

    private let queue = AppGroup.queue
    private var pipelines: [String: Pipeline] = [:]
    private var refreshes = 0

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
            do {
                try await Task.detached {
                    guard let store = AppGroup.transcriptStore() else {
                        throw Failure(message: "iCloud Drive is not available.", retryable: true)
                    }
                    try store.delete(transcript)
                }.value
            } catch {
                notice = "The transcript could not be deleted: \(error.localizedDescription)"
            }
            refresh()
        }
    }

    func refresh() {
        jobs = queue.jobs()
        refreshes += 1
        let current = refreshes
        Task.detached {
            let transcripts = AppGroup.transcriptStore()?.list() ?? []
            await MainActor.run {
                // A listing that was overtaken by a newer one is out of date.
                guard current == self.refreshes else { return }
                self.transcripts = transcripts
                self.isLoaded = true
            }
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
