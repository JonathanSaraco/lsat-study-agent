import Foundation

// MARK: - Provider-neutral types

enum LLMRole: String, Codable { case user, assistant }

struct LLMAttachment: Codable, Hashable {
    var mediaType: String      // image/jpeg, image/png
    var data: Data
}

struct LLMMessage: Codable, Identifiable, Hashable {
    var id = UUID()
    var role: LLMRole
    var text: String
    var images: [LLMAttachment] = []
    /// The provider's exact reply content, replayed unchanged on the next turn.
    /// Claude needs this: its thinking blocks must be sent back exactly as received.
    var providerPayload: Data?
    var providerID: String?
    var model: String?
}

struct LLMRequest {
    var system: String
    var messages: [LLMMessage]
    var maxTokens: Int = 16_000
}

struct LLMUsage: Codable, Equatable {
    var inputTokens = 0
    var outputTokens = 0
    var cacheReadTokens = 0
    var cacheWriteTokens = 0

    var total: Int { inputTokens + outputTokens + cacheReadTokens + cacheWriteTokens }
}

struct LLMReply {
    var text: String
    var payload: Data?
    var usage: LLMUsage
    var model: String
}

enum LLMError: LocalizedError {
    case disabled, missingKey(String), budgetExceeded(Int), refusal, invalidResponse, badConfiguration(String)
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .disabled: "AI features are off. Turn them on in Settings > AI."
        case .missingKey(let name): "Add your \(name) API key in Settings > AI."
        case .budgetExceeded(let cap): "You've reached this month's AI limit of \(cap.formatted()) tokens. Raise it in Settings > AI."
        case .refusal: "The model declined to answer this one. Try rephrasing the question."
        case .invalidResponse: "The AI provider sent a response the app couldn't read."
        case .badConfiguration(let detail): detail
        case .http(let code, let message): "AI request failed (\(code)): \(message)"
        }
    }
}

/// A remote (or local) language model. Add a provider by implementing this and registering it in `AIService`.
protocol LLMProvider {
    var id: String { get }
    var displayName: String { get }
    var model: String { get }
    func complete(_ request: LLMRequest) async throws -> LLMReply
}

// MARK: - Shared HTTP helper

enum HTTP {
    static func postJSON(_ url: URL, headers: [String: String], body: [String: Any],
                         timeout: TimeInterval = 300) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status) else {
            let message = (json?["error"] as? [String: Any])?["message"] as? String
                ?? (json?["error"] as? String)
                ?? String(data: data, encoding: .utf8) ?? "Unknown error"
            throw LLMError.http(status, message)
        }
        guard let json else { throw LLMError.invalidResponse }
        return json
    }
}
