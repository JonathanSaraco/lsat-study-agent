import Foundation
import Security

/// AI settings. Everything is off by default; the app works fully without a model.
enum AIKey {
    static let enabled = "ai.enabled"
    static let provider = "ai.provider"                  // "anthropic" | "openai-compatible"
    static let anthropicModel = "ai.anthropic.model"
    static let anthropicEffort = "ai.anthropic.effort"
    static let compatPreset = "ai.compat.preset"
    static let compatBaseURL = "ai.compat.baseURL"
    static let compatModel = "ai.compat.model"
    static let monthlyTokenCap = "ai.monthlyTokenCap"
    static let advisorUsesAI = "ai.advisorUsesAI"
}

enum AIConfig {
    private static var d: UserDefaults { .standard }

    static var enabled: Bool { d.bool(forKey: AIKey.enabled) }
    static var providerID: String { d.string(forKey: AIKey.provider) ?? "anthropic" }
    static var anthropicModel: String { d.string(forKey: AIKey.anthropicModel) ?? AnthropicProvider.defaultModel }
    static var anthropicEffort: String { d.string(forKey: AIKey.anthropicEffort) ?? "medium" }
    static var compatPreset: OpenAICompatibleProvider.Preset {
        let id = d.string(forKey: AIKey.compatPreset) ?? "ollama"
        return OpenAICompatibleProvider.presets.first { $0.id == id } ?? OpenAICompatibleProvider.presets[0]
    }
    static var compatBaseURL: String { d.string(forKey: AIKey.compatBaseURL) ?? compatPreset.baseURL }
    static var compatModel: String { d.string(forKey: AIKey.compatModel) ?? compatPreset.model }
    static var monthlyTokenCap: Int { d.object(forKey: AIKey.monthlyTokenCap) == nil ? 1_000_000 : d.integer(forKey: AIKey.monthlyTokenCap) }
    static var advisorUsesAI: Bool { d.bool(forKey: AIKey.advisorUsesAI) }
}

/// API keys live in the Keychain, never in UserDefaults.
enum KeychainStore {
    private static let service = "com.jsaraco.LSATStudyAgent.ai"

    static func get(_ account: String) -> String {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func set(_ value: String, for account: String) {
        SecItemDelete(base(account) as CFDictionary)
        guard !value.isEmpty else { return }
        var query = base(account)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

/// Token use per calendar month, with an estimated cost for Claude models.
struct UsageMonth: Codable, Equatable {
    var month: String
    var requests = 0
    var usage = LLMUsage()
    var estimatedUSD = 0.0
}

enum UsageLedger {
    private static let key = "ai.usageLedger"

    static func monthKey(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    static func all() -> [UsageMonth] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let months = try? JSONDecoder().decode([UsageMonth].self, from: data) else { return [] }
        return months
    }

    static func current() -> UsageMonth {
        all().first { $0.month == monthKey() } ?? UsageMonth(month: monthKey())
    }

    static func record(_ usage: LLMUsage, model: String) {
        var months = all()
        let key = monthKey()
        var month = months.first { $0.month == key } ?? UsageMonth(month: key)
        month.requests += 1
        month.usage.inputTokens += usage.inputTokens
        month.usage.outputTokens += usage.outputTokens
        month.usage.cacheReadTokens += usage.cacheReadTokens
        month.usage.cacheWriteTokens += usage.cacheWriteTokens
        month.estimatedUSD += AnthropicProvider.estimatedCost(usage, model: model) ?? 0
        months.removeAll { $0.month == key }
        months.insert(month, at: 0)
        if let data = try? JSONEncoder().encode(Array(months.prefix(12))) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

/// The single gate every AI call goes through: on/off switch, provider choice, monthly cap and usage tracking.
enum AIService {
    static var isEnabled: Bool { AIConfig.enabled }

    static func activeProvider() throws -> LLMProvider {
        guard AIConfig.enabled else { throw LLMError.disabled }
        switch AIConfig.providerID {
        case "openai-compatible":
            let preset = AIConfig.compatPreset
            return OpenAICompatibleProvider(preset: preset, baseURL: AIConfig.compatBaseURL, model: AIConfig.compatModel,
                                            apiKey: KeychainStore.get("openai-compatible.\(preset.id)"))
        default:
            return AnthropicProvider(apiKey: KeychainStore.get("anthropic"), model: AIConfig.anthropicModel,
                                     effort: AIConfig.anthropicEffort)
        }
    }

    static func complete(_ request: LLMRequest) async throws -> (LLMReply, LLMProvider) {
        let provider = try activeProvider()
        let cap = AIConfig.monthlyTokenCap
        if cap > 0, UsageLedger.current().usage.total >= cap { throw LLMError.budgetExceeded(cap) }
        let reply = try await provider.complete(request)
        UsageLedger.record(reply.usage, model: reply.model)
        return (reply, provider)
    }

    /// A tiny request to check the key and model.
    static func testConnection() async -> String {
        do {
            let (reply, provider) = try await complete(LLMRequest(
                system: "You are a connection test. Reply with exactly: Ready.",
                messages: [LLMMessage(role: .user, text: "Test")], maxTokens: 2_000))
            return "Connected to \(provider.displayName): \"\(reply.text.prefix(60))\""
        } catch {
            return error.localizedDescription
        }
    }
}
