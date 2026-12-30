import Foundation

/// A small client for the Anthropic Messages API (there is no official
/// Swift SDK). One request at a time, non-streaming; the key is passed in
/// by the app (Keychain) and never logged.
public struct AnthropicClient: Sendable {
    /// The model for every AI feature (docs/EXECUTE_WORKOUT_PLAN.md, Phase 5).
    public static let model = "claude-haiku-5-5"
    public static let apiVersion = "2026-10-21"
    static let baseURL = URL(string: "https://api.anthropic.com/v1/")!

    /// Sends a request and returns the body and HTTP response. Tests pass a fake.
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let apiKey: String
    private let transport: Transport
    /// Retries for 429 (rate limited) and 529 (overloaded).
    var maxRetries = 2

    public init(apiKey: String, transport: Transport? = nil) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.transport = transport ?? { request in try await URLSession.shared.data(for: request) }
    }

    /// `POST /v1/messages` with a JSON body; returns the decoded response.
    public func createMessage(_ body: [String: Any]) async throws -> MessageResponse {
        var request = makeRequest("messages", method: "POST")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        request.timeoutInterval = 120
        let data = try await send(request)
        do {
            return try JSONDecoder().decode(MessageResponse.self, from: data)
        } catch {
            throw CoachAIError.badResponse("The reply from Claude couldn't be read.")
        }
    }

    /// `GET /v1/models` (free): succeeds when the key works.
    public func testKey() async throws {
        _ = try await send(makeRequest("models?limit=1", method: "GET"))
    }

    // MARK: HTTP

    private func makeRequest(_ path: String, method: String) -> URLRequest {
        var request = URLRequest(url: URL(string: path, relativeTo: Self.baseURL)!)
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        guard !apiKey.isEmpty else { throw CoachAIError.noKey }
        var attempt = 0
        while true {
            let data: Data, response: URLResponse
            do {
                (data, response) = try await transport(request)
            } catch let error as URLError {
                throw error.code == .timedOut ? CoachAIError.timedOut : CoachAIError.offline
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return data }
            if (status == 429 || status == 529), attempt < maxRetries {
                attempt += 1
                let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "retry-after")
                let wait = min(Double(header ?? "") ?? Double(attempt * 2), 20)
                try await Task.sleep(for: .seconds(wait))
                continue
            }
            throw CoachAIError(status: status, body: data)
        }
    }
}

/// The parts of a Messages API response the app reads.
public struct MessageResponse: Decodable, Sendable {
    public struct Block: Decodable, Sendable {
        public let type: String
        public let text: String?
    }
    public let content: [Block]
    public let stopReason: String?

    enum CodingKeys: String, CodingKey {
        case content
        case stopReason = "stop_reason"
    }

    /// The text of the reply, after checking it finished normally.
    public func finishedText() throws -> String {
        switch stopReason {
        case "refusal": throw CoachAIError.refused
        case "max_tokens": throw CoachAIError.truncated
        default: break
        }
        let text = content.filter { $0.type == "text" }.compactMap(\.text).joined()
        guard !text.isEmpty else { throw CoachAIError.badResponse("Claude sent an empty reply.") }
        return text
    }
}

public enum CoachAIError: LocalizedError, Equatable {
    case noKey
    case invalidKey
    case rateLimited
    case overloaded
    case offline
    case timedOut
    case refused
    case truncated
    case badResponse(String)
    case http(Int, String)
    case invalidWorkout(String)

    init(status: Int, body: Data) {
        let message = (try? JSONDecoder().decode(APIErrorBody.self, from: body))?.error.message ?? ""
        switch status {
        case 401, 403: self = .invalidKey
        case 429: self = .rateLimited
        case 529: self = .overloaded
        default: self = .http(status, message)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .noKey: "Add your Anthropic API key in Settings ▸ Coach AI."
        case .invalidKey: "Anthropic didn't accept the API key. Check it in Settings ▸ Coach AI."
        case .rateLimited: "Too many requests to Claude right now. Try again in a minute."
        case .overloaded: "Claude is busy right now. Try again in a minute."
        case .offline: "Couldn't reach Anthropic. Check your internet connection."
        case .timedOut: "Claude took too long to answer. Try again."
        case .refused: "Claude declined to write that workout. Try asking another way."
        case .truncated: "The workout was too long for one reply. Try a shorter workout."
        case .badResponse(let m): m
        case .http(let code, let m): m.isEmpty ? "Anthropic returned an error (\(code))." : "Anthropic: \(m)"
        case .invalidWorkout(let m): "The workout Claude wrote doesn't work: \(m)"
        }
    }
}

private struct APIErrorBody: Decodable {
    struct Inner: Decodable { let message: String }
    let error: Inner
}
