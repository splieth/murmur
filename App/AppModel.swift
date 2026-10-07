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
        Task.detached {
            try? AppGroup.transcriptStore()?.delete(transcript)
        }
    }

    func refresh() {
        jobs = queue.jobs()
        Task.detached {
            let transcripts = AppGroup.transcriptStore()?.list() ?? []
            await MainActor.run {
                self.transcripts = transcripts
                self.isLoaded = true
            }
        }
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
