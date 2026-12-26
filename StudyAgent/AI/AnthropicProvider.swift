import Foundation

/// Claude through the Anthropic Messages API (raw HTTPS; there is no official Swift SDK).
///
/// - Thinking is adaptive by default on the current models, so the request leaves `thinking` out and sets `effort`.
/// - Assistant turns are replayed with their exact `content` blocks (thinking blocks included); Claude rejects
///   conversations whose earlier turns were edited.
/// - Top-level `cache_control` turns on prompt caching, so follow-up questions in a thread re-read the passage cheaply.
/// - Opus and Sonnet requests opt into server-side refusal fallbacks.
struct AnthropicProvider: LLMProvider {
    struct ModelOption: Identifiable, Hashable {
        var id: String
        var name: String
        var inputPerMTok: Double
        var outputPerMTok: Double
        var cacheReadPerMTok: Double
        var note: String
        var supportsFallbacks: Bool
    }

    /// Prices are USD per million tokens, from Anthropic's pricing as of December 2026.
    static let models: [ModelOption] = [
        .init(id: "claude-opus-5-6", name: "Claude Opus 5.6", inputPerMTok: 4, outputPerMTok: 20, cacheReadPerMTok: 0.20,
              note: "Most capable. Best for the hardest LR explanations. Requires 30-day data retention on your API account.",
              supportsFallbacks: true),
        .init(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6", inputPerMTok: 2, outputPerMTok: 10, cacheReadPerMTok: 0.10,
              note: "Strong reasoning at half the price of Opus.", supportsFallbacks: true),
        .init(id: "claude-haiku-5-5", name: "Claude Haiku 5.5", inputPerMTok: 0.10, outputPerMTok: 0.50, cacheReadPerMTok: 0.01,
              note: "Fastest and cheapest Claude, about 40x cheaper than Opus. Try it first if cost worries you.",
              supportsFallbacks: false)
    ]

    static let defaultModel = "claude-opus-5-6"
    static let efforts = ["low", "medium", "high"]

    var apiKey: String
    var model: String
    var effort: String

    var id: String { "anthropic" }
    var displayName: String { Self.models.first { $0.id == model }?.name ?? model }

    func complete(_ request: LLMRequest) async throws -> LLMReply {
        guard !apiKey.isEmpty else { throw LLMError.missingKey("Anthropic") }
        let option = Self.models.first { $0.id == model }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": request.maxTokens,
            "system": request.system,
            "messages": request.messages.map(encode),
            "cache_control": ["type": "ephemeral"],
            "output_config": ["effort": effort]
        ]
        var headers = [
            "x-api-key": apiKey,
            "anthropic-version": "2026-10-21"
        ]
        if option?.supportsFallbacks ?? false {
            body["fallbacks"] = "default"
            headers["anthropic-beta"] = "server-side-fallback-2026-07-01"
        }

        let json = try await HTTP.postJSON(URL(string: "https://api.anthropic.com/v1/messages")!, headers: headers, body: body)
        if (json["stop_reason"] as? String) == "refusal" { throw LLMError.refusal }
        guard let content = json["content"] as? [[String: Any]] else { throw LLMError.invalidResponse }

        let text = content.filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n\n")
        let usage = json["usage"] as? [String: Any] ?? [:]
        return LLMReply(
            text: text,
            payload: try? JSONSerialization.data(withJSONObject: content),
            usage: LLMUsage(inputTokens: usage["input_tokens"] as? Int ?? 0,
                            outputTokens: usage["output_tokens"] as? Int ?? 0,
                            cacheReadTokens: usage["cache_read_input_tokens"] as? Int ?? 0,
                            cacheWriteTokens: usage["cache_creation_input_tokens"] as? Int ?? 0),
            model: json["model"] as? String ?? model
        )
    }

    /// Assistant turns from Claude are replayed as the exact content array it returned.
    private func encode(_ message: LLMMessage) -> [String: Any] {
        if message.role == .assistant, message.providerID == id, let payload = message.providerPayload,
           let blocks = try? JSONSerialization.jsonObject(with: payload) {
            return ["role": "assistant", "content": blocks]
        }
        var blocks: [[String: Any]] = message.images.map {
            ["type": "image", "source": ["type": "base64", "media_type": $0.mediaType, "data": $0.data.base64EncodedString()]]
        }
        blocks.append(["type": "text", "text": message.text.isEmpty ? "(image)" : message.text])
        return ["role": message.role.rawValue, "content": blocks]
    }

    static func estimatedCost(_ usage: LLMUsage, model: String) -> Double? {
        guard let m = models.first(where: { $0.id == model || model.hasPrefix($0.id) }) else { return nil }
        let perToken = 1_000_000.0
        return Double(usage.inputTokens) * m.inputPerMTok / perToken
            + Double(usage.cacheWriteTokens) * m.inputPerMTok * 1.25 / perToken
            + Double(usage.cacheReadTokens) * m.cacheReadPerMTok / perToken
            + Double(usage.outputTokens) * m.outputPerMTok / perToken
    }
}
