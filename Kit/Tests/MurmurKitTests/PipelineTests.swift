import Foundation
import Testing
@testable import MurmurKit

/// A pipeline against a stubbed sidecar, with its folders in a temp directory.
struct Harness {
    let pipeline: Pipeline
    let queue: JobQueue
    let store: TranscriptStore
    let server: Server
    let events: AsyncStream<Pipeline.Event>
    private let directory = temporaryDirectory()

    init(
        answers: [StubSidecar.Answer],
        token: String = "",
        viaOpenAI: Bool = false,
        hasServer: Bool = true,
        storeAvailable: @escaping @Sendable () -> Bool = { true }
    ) {
        let queue = JobQueue(root: directory.appending(path: "Queue"))
        let store = TranscriptStore(directory: directory.appending(path: "Transcripts"))
        var server = StubSidecar.server(token: token, answering: answers)
        server.viaOpenAI = viaOpenAI
        pipeline = Pipeline(
            name: "test",
            configuration: StubSidecar.configuration,
            queue: queue,
            server: { [server] in hasServer ? server : nil },
            store: { storeAvailable() ? store : nil },
            lostUploadGrace: .zero
        )
        let (events, continuation) = AsyncStream.makeStream(of: Pipeline.Event.self)
        pipeline.onEvent { continuation.yield($0) }
        self.queue = queue
        self.store = store
        self.server = server
        self.events = events
    }

    func record(title: String? = nil) throws -> Job {
        try queue.add(
            audio: audioFile(in: directory), source: .recording, title: title,
            createdAt: Date(timeIntervalSince1970: 1_796_593_867)
        )
    }

    /// The next event that is not `.started`.
    func result() async -> Pipeline.Event? {
        for await event in events {
            if case .started = event { continue }
            return event
        }
        return nil
    }
}

let hello = StubSidecar.Answer(status: 200, body: #"{"text": "Hallo Anna", "duration_ms": 10, "filtered_reason": null}"#)
let silence = StubSidecar.Answer(status: 200, body: #"{"text": null, "duration_ms": 0, "filtered_reason": "silence"}"#)
let unavailable = StubSidecar.Answer(status: 503, body: #"{"detail": "Backend is disabled"}"#)

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool
    init(_ value: Bool) { self.value = value }
    var isSet: Bool { lock.withLock { value } }
    func set(_ newValue: Bool) { lock.withLock { value = newValue } }
}

@Suite struct PipelineTests {
    @Test func savesTheTranscriptAndDropsTheAudio() async throws {
        let harness = Harness(answers: [hello], token: "secret")
        let job = try harness.record()

        harness.pipeline.submit(job)

        guard case .saved(_, let url) = await harness.result() else {
            Issue.record("expected a saved transcript")
            return
        }
        #expect(try String(contentsOf: url, encoding: .utf8) == "Hallo Anna\n")
        #expect(harness.queue.jobs().isEmpty)

        let request = try #require(StubSidecar.requests(to: harness.server).first)
        #expect(request.url?.path() == "/v1/transcribe")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
    }

    @Test func asksTheSidecarForOpenAIWhenSet() async throws {
        let harness = Harness(answers: [hello], viaOpenAI: true)
        harness.pipeline.submit(try harness.record())
        _ = await harness.result()

        let body = try #require(StubSidecar.bodies(to: harness.server).first)
        #expect(String(decoding: body, as: UTF8.self).contains("name=\"backend\"\r\n\r\nopenai\r\n"))
    }

    @Test func sendsOnlyTheAudioByDefault() async throws {
        let harness = Harness(answers: [hello])
        harness.pipeline.submit(try harness.record())
        _ = await harness.result()

        let body = try #require(StubSidecar.bodies(to: harness.server).first)
        #expect(!String(decoding: body, as: UTF8.self).contains("name=\"backend\""))
        #expect(String(decoding: body, as: UTF8.self).contains("name=\"file\""))
    }

    @Test func writesWhatWasAttachedToTheJob() async throws {
        let harness = Harness(answers: [hello])
        let job = try harness.record()
        try harness.queue.setMetadata(Metadata(contact: "Anna Example", tags: ["todo"]), for: job)
        harness.pipeline.submit(job)

        guard case .saved(_, let url) = await harness.result() else {
            Issue.record("expected a saved transcript")
            return
        }
        let saved = try harness.store.read(Transcript(url: url))
        #expect(saved.text == "Hallo Anna")
        #expect(saved.metadata == Metadata(contact: "Anna Example", tags: ["todo"]))
    }

    @Test func silenceDropsTheJobWithoutATranscript() async throws {
        let harness = Harness(answers: [silence])
        harness.pipeline.submit(try harness.record())

        guard case .nothingHeard = await harness.result() else {
            Issue.record("expected nothingHeard")
            return
        }
        #expect(harness.queue.jobs().isEmpty)
        #expect(harness.store.list().isEmpty)
    }

    @Test func failureKeepsTheAudioAndResumeTriesAgain() async throws {
        let harness = Harness(answers: [unavailable, hello])
        let job = try harness.record()
        harness.pipeline.submit(job)

        guard case .failed(let failed, let failure) = await harness.result() else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure == Failure(message: "Backend is disabled", retryable: true))
        #expect(failed.attempts == 1)
        #expect(harness.queue.job(job.id)?.state == .failed(failure))
        #expect(FileManager.default.fileExists(atPath: harness.queue.audioURL(for: job).path))

        await harness.pipeline.resume()

        guard case .saved = await harness.result() else {
            Issue.record("expected a saved transcript")
            return
        }
        #expect(harness.queue.jobs().isEmpty)
    }

    @Test func resumeGivesUpAfterThreeAttempts() async throws {
        let harness = Harness(answers: [hello])
        var job = try harness.record()
        job.state = .failed(Failure(message: "offline", retryable: true))
        job.attempts = Pipeline.maxAttempts
        try harness.queue.update(job)

        await harness.pipeline.resume()

        #expect(StubSidecar.requests(to: harness.server).isEmpty)

        await harness.pipeline.retry(job)
        guard case .saved = await harness.result() else {
            Issue.record("expected retry to upload again")
            return
        }
    }

    @Test func resumeLeavesPermanentFailuresAlone() async throws {
        let harness = Harness(answers: [hello])
        var job = try harness.record()
        job.state = .failed(Failure(message: "too large", retryable: false))
        job.attempts = 1
        try harness.queue.update(job)

        await harness.pipeline.resume()

        #expect(StubSidecar.requests(to: harness.server).isEmpty)
    }

    @Test func resumeLeavesUploadsOfOtherPipelinesAlone() async throws {
        let harness = Harness(answers: [hello])
        var job = try harness.record()
        job.state = .uploading
        job.owner = "share"
        try harness.queue.update(job)

        await harness.pipeline.resume()

        #expect(StubSidecar.requests(to: harness.server).isEmpty)
    }

    @Test func resumeRestartsAnUploadItLost() async throws {
        let harness = Harness(answers: [hello])
        var job = try harness.record()
        job.state = .uploading
        job.owner = "test"
        try harness.queue.update(job)

        await harness.pipeline.resume()

        guard case .saved = await harness.result() else {
            Issue.record("expected a saved transcript")
            return
        }
    }

    @Test func keepsTheTextUntilThereIsSomewhereToSaveIt() async throws {
        let available = Flag(false)
        let harness = Harness(answers: [hello], storeAvailable: { available.isSet })
        let job = try harness.record(title: "Voice")
        harness.pipeline.submit(job)

        guard case .failed(_, let failure) = await harness.result() else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.message == "iCloud Drive is not available.")
        #expect(harness.queue.job(job.id)?.state == .transcribed)

        available.set(true)
        await harness.pipeline.resume()

        guard case .saved(_, let url) = await harness.result() else {
            Issue.record("expected a saved transcript")
            return
        }
        #expect(url.lastPathComponent.hasSuffix(" Voice.md"))
        #expect(StubSidecar.requests(to: harness.server).count == 1)
        #expect(harness.queue.jobs().isEmpty)
    }

    @Test func withoutServerTheJobWaitsAndCostsNoAttempt() async throws {
        let harness = Harness(answers: [], hasServer: false)
        let job = try harness.record()
        harness.pipeline.submit(job)

        guard case .failed(let failed, let failure) = await harness.result() else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.retryable)
        #expect(failed.attempts == 0)
    }

    @Test func unreachableSidecarCanBeRetried() async throws {
        let harness = Harness(answers: [])
        harness.pipeline.submit(try harness.record())

        guard case .failed(_, let failure) = await harness.result() else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.retryable)
    }

    @Test func submittingTwiceUploadsOnce() async throws {
        let harness = Harness(answers: [hello, hello])
        let job = try harness.record()

        harness.pipeline.submit(job)
        harness.pipeline.submit(job)

        guard case .saved = await harness.result() else {
            Issue.record("expected a saved transcript")
            return
        }
        #expect(StubSidecar.requests(to: harness.server).count == 1)
        #expect(harness.store.list().count == 1)
    }

    @Test func deleteRemovesTheJob() async throws {
        let harness = Harness(answers: [])
        let job = try harness.record()
        await harness.pipeline.delete(job)
        #expect(harness.queue.jobs().isEmpty)
    }
}
