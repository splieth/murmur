import Foundation
@testable import DictatorKit

func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "dictator-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func audioFile(in directory: URL, name: String = "note.m4a", bytes: String = "audio") -> URL {
    let url = directory.appending(path: name)
    try! Data(bytes.utf8).write(to: url)
    return url
}

/// Answers requests by host, so tests that run in parallel do not share state.
final class StubSidecar: URLProtocol, @unchecked Sendable {
    struct Answer {
        var status: Int
        var body: String
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var answers: [String: [Answer]] = [:]
    nonisolated(unsafe) private static var requests: [String: [URLRequest]] = [:]

    /// Returns a server whose requests are answered in the given order.
    static func server(token: String = "", answering answers: [Answer]) -> Server {
        let host = "\(UUID().uuidString.lowercased()).test"
        lock.withLock { self.answers[host] = answers }
        return Server(baseURL: URL(string: "http://\(host)")!, token: token)
    }

    static func requests(to server: Server) -> [URLRequest] {
        lock.withLock { requests[server.baseURL.host()!] ?? [] }
    }

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubSidecar.self]
        return configuration
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let host = request.url!.host()!
        let answer = Self.lock.withLock { () -> Answer? in
            Self.requests[host, default: []].append(request)
            guard var queued = Self.answers[host], !queued.isEmpty else { return nil }
            let next = queued.removeFirst()
            Self.answers[host] = queued
            return next
        }
        guard let answer else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: answer.status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
