import Foundation
import Testing
@testable import MurmurKit

@Suite struct ServerTests {
    @Test(arguments: [
        ("mac.tail1234.ts.net", "https://mac.tail1234.ts.net"),
        ("https://mac.tail1234.ts.net/", "https://mac.tail1234.ts.net"),
        ("127.0.0.1:7702", "http://127.0.0.1:7702"),
        ("localhost:7702", "http://localhost:7702"),
        ("  http://192.168.1.20:7702  ", "http://192.168.1.20:7702"),
    ])
    func readsAddressesAsTyped(typed: String, expected: String) {
        #expect(Server(address: typed)?.baseURL.absoluteString == expected)
    }

    @Test(arguments: ["", "   ", "ftp://mac.local", "http://"])
    func rejectsUnusableAddresses(typed: String) {
        #expect(Server(address: typed) == nil)
    }

    @Test func transcribeRequestCarriesTokenAndBoundary() {
        let server = Server(address: "127.0.0.1:7702", token: " secret ")!
        let request = server.transcribeRequest(boundary: "xyz")
        #expect(request.url?.absoluteString == "http://127.0.0.1:7702/v1/transcribe")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=xyz")
    }

    @Test func sendsNoAuthorizationWithoutToken() {
        let request = Server(address: "127.0.0.1:7702")!.transcribeRequest(boundary: "xyz")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func infoReportsWhatIsLoaded() async throws {
        let server = StubSidecar.server(answering: [.init(status: 200, body: """
        {"backend": "mlx-whisper", "configured_backend": "mlx-whisper", "model": "large-v3-turbo",
         "language": null, "bias": {"names": [], "words": []},
         "openai": {"available": true, "model": "whisper-1"}, "uptime_seconds": 5,
         "request_count": 0, "pending_requests": 0, "load_error": null}
        """)])
        let info = try await server.info(session: URLSession(configuration: StubSidecar.configuration))
        #expect(info == ServerInfo(
            backend: "mlx-whisper", model: "large-v3-turbo", loadError: nil,
            openAI: .init(available: true, model: "whisper-1")
        ))
    }

    @Test func infoFromAnOlderSidecarHasNoOpenAI() async throws {
        let server = StubSidecar.server(answering: [.init(status: 200, body: """
        {"backend": "mlx-whisper", "configured_backend": "mlx-whisper", "model": "large-v3-turbo",
         "language": null, "bias": {"names": [], "words": []}, "uptime_seconds": 5,
         "request_count": 0, "pending_requests": 0, "load_error": null}
        """)])
        let info = try await server.info(session: URLSession(configuration: StubSidecar.configuration))
        #expect(info == ServerInfo(backend: "mlx-whisper", model: "large-v3-turbo", loadError: nil))
    }

    @Test func asksForOpenAIOnlyWhenSet() {
        let local = Server(address: "127.0.0.1:7702")!
        let openAI = Server(address: "127.0.0.1:7702", viaOpenAI: true)!
        #expect(local.formFields.isEmpty)
        #expect(openAI.formFields.map(\.name) == ["backend"])
        #expect(openAI.formFields.map(\.value) == ["openai"])
    }

    @Test func infoFailsOnWrongToken() async {
        let server = StubSidecar.server(answering: [.init(status: 401, body: #"{"detail": "Unauthorized"}"#)])
        await #expect(throws: Failure(message: "The sidecar did not accept the API token.", retryable: false)) {
            try await server.info(session: URLSession(configuration: StubSidecar.configuration))
        }
    }
}

@Suite struct ReadinessTests {
    private let openAI = ServerInfo.OpenAI(available: true, model: "whisper-1")

    @Test func namesTheLoadedModel() throws {
        let info = ServerInfo(backend: "mlx-whisper", model: "large-v3", loadError: nil, openAI: openAI)
        #expect(try info.summary(viaOpenAI: false) == "mlx-whisper, large-v3")
    }

    @Test func withoutALoadedModelItSaysWhy() {
        let info = ServerInfo(backend: nil, model: nil, loadError: "no such model", openAI: openAI)
        #expect(throws: Failure(message: "no such model", retryable: false)) {
            try info.summary(viaOpenAI: false)
        }
    }

    @Test func namesOpenAIWhenRecordingsGoThere() throws {
        // The sidecar's own model does not matter on this route.
        let info = ServerInfo(backend: nil, model: nil, loadError: "no such model", openAI: openAI)
        #expect(try info.summary(viaOpenAI: true) == "openai, whisper-1")
    }

    @Test func aSidecarWithoutAKeyCannotUseOpenAI() {
        let info = ServerInfo(
            backend: "mlx-whisper", model: "large-v3", loadError: nil,
            openAI: .init(available: false, model: "whisper-1")
        )
        #expect(throws: Failure(message: "The sidecar has no OpenAI API key.", retryable: false)) {
            try info.summary(viaOpenAI: true)
        }
    }

    @Test func anOlderSidecarCannotUseOpenAI() {
        let info = ServerInfo(backend: "mlx-whisper", model: "large-v3", loadError: nil)
        #expect(throws: Failure(
            message: "This sidecar is too old to pass recordings on to OpenAI. Update whisper-sidecar.",
            retryable: false
        )) {
            try info.summary(viaOpenAI: true)
        }
    }
}

@Suite struct OutcomeTests {
    @Test func readsTranscript() {
        let body = #"{"text": " Hallo Anna ", "backend": "faster-whisper", "model": "base", "duration_ms": 12, "filtered_reason": null, "vad_trimmed_ms": 0}"#
        #expect(Outcome(status: 200, body: Data(body.utf8)) == .transcript("Hallo Anna"))
    }

    @Test func silenceIsNotAnError() {
        let body = #"{"text": null, "duration_ms": 0, "filtered_reason": "silence"}"#
        #expect(Outcome(status: 200, body: Data(body.utf8)) == .nothingHeard)
    }

    @Test func filteredResultKeepsTheAudio() {
        let body = #"{"text": null, "duration_ms": 400, "filtered_reason": "repetition"}"#
        guard case .failed(let failure) = Outcome(status: 200, body: Data(body.utf8)) else {
            Issue.record("expected a failure")
            return
        }
        #expect(!failure.retryable)
        #expect(failure.message.contains("repetition"))
    }

    @Test(arguments: [(401, false), (413, false), (400, false), (502, true), (503, true), (500, true)])
    func mapsStatusToRetry(status: Int, retryable: Bool) {
        guard case .failed(let failure) = Outcome(status: status, body: Data()) else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.retryable == retryable)
    }

    @Test func usesTheSidecarsExplanation() {
        let body = #"{"detail": "Backend could not be loaded: no model"}"#
        #expect(Outcome(status: 503, body: Data(body.utf8))
            == .failed(Failure(message: "Backend could not be loaded: no model", retryable: true)))
    }

    @Test func unreadableAnswerCanBeRetried() {
        #expect(Outcome(status: 200, body: Data("<html>".utf8))
            == .failed(Failure(message: "The sidecar sent an answer Murmur cannot read.", retryable: true)))
    }
}

@Suite struct MultipartTests {
    @Test func wrapsTheFile() throws {
        let directory = temporaryDirectory()
        let audio = audioFile(in: directory, name: "Sprachnachricht \"1\".OPUS", bytes: "OggS")
        let body = directory.appending(path: "body")
        try Multipart.writeBody(file: audio, fileName: audio.lastPathComponent, boundary: "b", to: body)
        let expected = "--b\r\n"
            + "Content-Disposition: form-data; name=\"file\"; filename=\"audio.opus\"\r\n"
            + "Content-Type: application/octet-stream\r\n\r\n"
            + "OggS\r\n--b--\r\n"
        #expect(try String(contentsOf: body, encoding: .utf8) == expected)
    }

    @Test func writesFieldsBeforeTheFile() throws {
        let directory = temporaryDirectory()
        let audio = audioFile(in: directory, name: "note.m4a", bytes: "audio")
        let body = directory.appending(path: "body")
        try Multipart.writeBody(
            file: audio, fileName: audio.lastPathComponent, fields: [("backend", "openai")],
            boundary: "b", to: body
        )
        let expected = "--b\r\n"
            + "Content-Disposition: form-data; name=\"backend\"\r\n\r\n"
            + "openai\r\n"
            + "--b\r\n"
            + "Content-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\n"
            + "Content-Type: application/octet-stream\r\n\r\n"
            + "audio\r\n--b--\r\n"
        #expect(try String(contentsOf: body, encoding: .utf8) == expected)
    }

    @Test func fileWithoutExtensionGetsBin() {
        #expect(Multipart.safeName("recording") == "audio.bin")
    }
}
