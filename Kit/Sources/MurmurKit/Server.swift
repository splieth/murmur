import Foundation

public struct Server: Sendable, Equatable {
    public var baseURL: URL
    public var token: String

    public init(baseURL: URL, token: String = "") {
        self.baseURL = baseURL
        self.token = token
    }

    /// Takes an address the way people type it. Without a scheme, IP
    /// addresses and localhost get http and every other host gets https.
    public init?(address: String, token: String = "") {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            let local = text.hasPrefix("localhost") || text.first?.isNumber == true
            text = (local ? "http://" : "https://") + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty
        else { return nil }
        self.init(baseURL: url, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public func transcribeRequest(boundary: String) -> URLRequest {
        var request = request(path: "v1/transcribe")
        request.httpMethod = "POST"
        request.setValue(Multipart.contentType(boundary: boundary), forHTTPHeaderField: "Content-Type")
        return request
    }

    public func infoRequest() -> URLRequest {
        var request = request(path: "v1/info")
        request.timeoutInterval = 10
        return request
    }

    private func request(path: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }
}

public struct ServerInfo: Decodable, Sendable, Equatable {
    public let backend: String?
    public let model: String?
    public let loadError: String?

    enum CodingKeys: String, CodingKey {
        case backend, model
        case loadError = "load_error"
    }
}

extension Server {
    /// Asks `/v1/info`, which also checks the token.
    public func info(session: URLSession = .shared) async throws -> ServerInfo {
        let (data, response) = try await session.data(for: infoRequest())
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure(status: status, body: data) }
        return try JSONDecoder().decode(ServerInfo.self, from: data)
    }
}
