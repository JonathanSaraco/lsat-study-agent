import Foundation

/// Any provider that speaks the OpenAI Chat Completions format. One implementation covers a local Ollama server
/// (free), Google Gemini's OpenAI-compatible endpoint, DeepSeek, OpenRouter, OpenAI and others.
struct OpenAICompatibleProvider: LLMProvider {
    struct Preset: Identifiable, Hashable {
        var id: String
        var name: String
        var baseURL: String
        var model: String
        var needsKey: Bool
        var note: String
    }

    /// Model names change often. Check each provider's model list and edit the name in Settings.
    static let presets: [Preset] = [
        .init(id: "ollama", name: "Ollama (local, free)", baseURL: "http://localhost:11434/v1", model: "llama3.2",
              needsKey: false,
              note: "Runs on your Mac at no cost and nothing leaves your machine. Install Ollama, then run `ollama pull llama3.2`. On iPhone, set the URL to your Mac's local address. Quality is well below Claude on hard LR questions."),
        .init(id: "gemini", name: "Google Gemini", baseURL: "https://generativelanguage.googleapis.com/v1beta/openai",
              model: "gemini-2.5-flash", needsKey: true,
              note: "Low-cost hosted models. Get a key from Google AI Studio and check its current pricing and free-tier limits."),
        .init(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", model: "deepseek-chat",
              needsKey: true, note: "Very low-cost hosted reasoning models. Text only: no images."),
        .init(id: "openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", model: "",
              needsKey: true, note: "One key for many models, including free ones. Enter any model ID from openrouter.ai/models."),
        .init(id: "custom", name: "Custom endpoint", baseURL: "", model: "", needsKey: true,
              note: "Any OpenAI-compatible /chat/completions endpoint.")
    ]

    var preset: Preset
    var baseURL: String
    var model: String
    var apiKey: String

    var id: String { "openai-compatible" }
    var displayName: String { "\(preset.name) · \(model)" }

    func complete(_ request: LLMRequest) async throws -> LLMReply {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + "/chat/completions"), !trimmed.isEmpty else {
            throw LLMError.badConfiguration("Set a base URL for \(preset.name) in Settings > AI.")
        }
        guard !model.isEmpty else { throw LLMError.badConfiguration("Set a model name for \(preset.name) in Settings > AI.") }
        if preset.needsKey && apiKey.isEmpty { throw LLMError.missingKey(preset.name) }

        var messages: [[String: Any]] = [["role": "system", "content": request.system]]
        messages += request.messages.map { m in
            guard !m.images.isEmpty else { return ["role": m.role.rawValue, "content": m.text] }
            var parts: [[String: Any]] = [["type": "text", "text": m.text]]
            parts += m.images.map {
                ["type": "image_url", "image_url": ["url": "data:\($0.mediaType);base64,\($0.data.base64EncodedString())"]]
            }
            return ["role": m.role.rawValue, "content": parts]
        }
        var headers: [String: String] = [:]
        if !apiKey.isEmpty { headers["Authorization"] = "Bearer \(apiKey)" }

        let json = try await HTTP.postJSON(url, headers: headers, body: ["model": model, "messages": messages])
        guard let choice = (json["choices"] as? [[String: Any]])?.first,
              let message = choice["message"] as? [String: Any] else { throw LLMError.invalidResponse }
        if (choice["finish_reason"] as? String) == "content_filter" { throw LLMError.refusal }
        let text = message["content"] as? String ?? ""
        let usage = json["usage"] as? [String: Any] ?? [:]
        return LLMReply(text: text, payload: nil,
                        usage: LLMUsage(inputTokens: usage["prompt_tokens"] as? Int ?? 0,
                                        outputTokens: usage["completion_tokens"] as? Int ?? 0),
                        model: json["model"] as? String ?? model)
    }
}
