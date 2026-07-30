import Foundation

public struct Failure: Error, Codable, Sendable, Equatable, LocalizedError {
    public var message: String
    /// Whether sending the same audio again can help.
    public var retryable: Bool

    public init(message: String, retryable: Bool) {
        self.message = message
        self.retryable = retryable
    }

    public var errorDescription: String? { message }
}

public enum Outcome: Sendable, Equatable {
    case transcript(String)
    case nothingHeard
    case failed(Failure)
}

struct TranscribeResponse: Decodable {
    let text: String?
    let filteredReason: String?

    enum CodingKeys: String, CodingKey {
        case text
        case filteredReason = "filtered_reason"
    }
}

extension Outcome {
    public init(status: Int, body: Data) {
        guard status == 200 else {
            self = .failed(Failure(status: status, body: body))
            return
        }
        guard let response = try? JSONDecoder().decode(TranscribeResponse.self, from: body) else {
            self = .failed(Failure(message: "The sidecar sent an answer Dictator cannot read.", retryable: true))
            return
        }
        let text = response.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty {
            self = .transcript(text)
        } else if let reason = response.filteredReason, reason != "silence" {
            // The filter can be wrong, so the audio stays in the queue.
            self = .failed(Failure(
                message: "The sidecar dropped the result as a hallucination (\(reason)).",
                retryable: false
            ))
        } else {
            self = .nothingHeard
        }
    }

    public init(error: any Error) {
        self = .failed(Failure(message: error.localizedDescription, retryable: true))
    }
}

extension Failure {
    init(status: Int, body: Data) {
        struct Detail: Decodable { let detail: String }
        let detail = (try? JSONDecoder().decode(Detail.self, from: body))?.detail
        switch status {
        case 401:
            self.init(message: "The sidecar did not accept the API token.", retryable: false)
        case 413:
            self.init(message: "The recording is larger than the sidecar accepts.", retryable: false)
        case 400:
            self.init(message: detail ?? "The sidecar rejected the upload.", retryable: false)
        case 502, 503:
            self.init(message: detail ?? "The sidecar could not transcribe (HTTP \(status)).", retryable: true)
        default:
            self.init(message: detail ?? "The sidecar answered with HTTP \(status).", retryable: true)
        }
    }
}
