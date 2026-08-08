import Foundation
import Testing
@testable import DictatorKit

/// Talks to a running sidecar. Set DICTATOR_SIDECAR to its address and
/// DICTATOR_AUDIO to a recording of somebody speaking.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["DICTATOR_SIDECAR"] != nil))
struct LiveTests {
    @Test func transcribesARecording() async throws {
        let environment = ProcessInfo.processInfo.environment
        let server = try #require(Server(
            address: environment["DICTATOR_SIDECAR"] ?? "",
            token: environment["DICTATOR_TOKEN"] ?? ""
        ))
        let audio = URL(fileURLWithPath: try #require(environment["DICTATOR_AUDIO"]))
        let directory = temporaryDirectory()
        let queue = JobQueue(root: directory.appending(path: "Queue"))
        let store = TranscriptStore(directory: directory.appending(path: "Transcripts"))
        let pipeline = Pipeline(
            name: "live", configuration: .ephemeral, queue: queue,
            server: { server }, store: { store }
        )
        let (events, continuation) = AsyncStream.makeStream(of: Pipeline.Event.self)
        pipeline.onEvent { continuation.yield($0) }

        _ = try await server.info()
        pipeline.submit(try queue.add(audio: audio, source: .recording))

        for await event in events {
            switch event {
            case .started:
                continue
            case .saved(_, let url):
                let text = try String(contentsOf: url, encoding: .utf8)
                print("Transcript: \(text)")
                #expect(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            case .nothingHeard:
                Issue.record("the sidecar heard nothing")
            case .failed(_, let failure):
                Issue.record("\(failure.message)")
            }
            break
        }
    }
}
