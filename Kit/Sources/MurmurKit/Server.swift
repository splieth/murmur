import Foundation

public struct Server: Sendable, Equatable {
    public var baseURL: URL
    public var token: String
    /// Asks the sidecar to pass every recording on to OpenAI, whatever
    /// model it runs itself.
    public var viaOpenAI: Bool

    public init(baseURL: URL, token: String = "", viaOpenAI: Bool = false) {
        self.baseURL = baseURL
        self.token = token
        self.viaOpenAI = viaOpenAI
    }

    /// Takes an address the way people type it. Without a scheme, IP
    /// addresses and localhost get http and every other host gets https.
    public init?(address: String, token: String = "", viaOpenAI: Bool = false) {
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
        self.init(
            baseURL: url, token: token.trimmingCharacters(in: .whitespacesAndNewlines), viaOpenAI: viaOpenAI
        )
    }

    /// The form fields an upload carries next to the audio.
    public var formFields: [(name: String, value: String)] {
        viaOpenAI ? [("backend", "openai")] : []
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
    /// What the sidecar uses when an upload asks for OpenAI.
    public struct OpenAI: Decodable, Sendable, Equatable {
        /// Whether the sidecar has an API key for OpenAI.
        public let available: Bool
        public let model: String

        public init(available: Bool, model: String) {
            self.available = available
            self.model = model
        }
    }

    public let backend: String?
    public let model: String?
    public let loadError: String?
    /// Missing from sidecars that cannot pass recordings on to OpenAI.
    public let openAI: OpenAI?

    public init(backend: String?, model: String?, loadError: String?, openAI: OpenAI? = nil) {
        self.backend = backend
        self.model = model
        self.loadError = loadError
        self.openAI = openAI
    }

    enum CodingKeys: String, CodingKey {
        case backend, model
        case loadError = "load_error"
        case openAI = "openai"
    }

    /// What will transcribe, for the settings to show. Throws when the
    /// sidecar cannot do what the settings ask of it.
    public func summary(viaOpenAI: Bool) throws -> String {
        if viaOpenAI {
            guard let openAI else {
                throw Failure(
                    message: "This sidecar is too old to pass recordings on to OpenAI. Update whisper-sidecar.",
                    retryable: false
                )
            }
            guard openAI.available else {
                throw Failure(message: "The sidecar has no OpenAI API key.", retryable: false)
            }
            return "openai, \(openAI.model)"
        }
        guard let backend else {
            throw Failure(message: loadError ?? "The sidecar has no backend loaded.", retryable: false)
        }
        return [backend, model].compactMap(\.self).joined(separator: ", ")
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
