import Foundation
import Security

@MainActor
final class LLMSettingsStore: ObservableObject {
    @Published private(set) var configuration: LLMConfiguration
    @Published private(set) var smartSource: SmartPracticeSource

    private let defaults: UserDefaults
    private let client: LLMClient

    private enum Key {
        static let baseURL = "llmBaseURL"
        static let modelName = "llmModelName"
        static let smartSource = "llmSmartSource"
    }

    init(defaults: UserDefaults = .standard, client: LLMClient = LLMClient()) {
        self.defaults = defaults
        self.client = client
        let baseURL = defaults.string(forKey: Key.baseURL) ?? "https://api.openai.com/v1"
        let modelName = defaults.string(forKey: Key.modelName) ?? "gpt-4o-mini"
        let apiKey = (try? LLMKeychain.read()) ?? ""
        self.configuration = LLMConfiguration(baseURL: baseURL, modelName: modelName, apiKey: apiKey)
        self.smartSource = defaults.string(forKey: Key.smartSource)
            .flatMap(SmartPracticeSource.init(rawValue:)) ?? .algorithm
    }

    func saveConfiguration(baseURL: String, modelName: String, apiKey: String) throws {
        let config = LLMConfiguration(baseURL: baseURL, modelName: modelName, apiKey: apiKey)
        _ = try config.endpointURL()
        if config.apiKey.isEmpty {
            try LLMKeychain.delete()
        } else {
            try LLMKeychain.save(config.apiKey)
        }
        defaults.set(config.baseURL, forKey: Key.baseURL)
        defaults.set(config.modelName, forKey: Key.modelName)
        configuration = config
    }

    func setSmartSource(_ source: SmartPracticeSource) {
        defaults.set(source.rawValue, forKey: Key.smartSource)
        smartSource = source
    }

    /// 先保存配置，再用极小 maxTokens 真实调用模型，返回耗时秒数
    @discardableResult
    func testConnection(baseURL: String, modelName: String, apiKey: String) async throws -> TimeInterval {
        try saveConfiguration(baseURL: baseURL, modelName: modelName, apiKey: apiKey)
        let start = Date()
        _ = try await client.complete(
            configuration: configuration,
            systemPrompt: "You are a connectivity check.",
            userPrompt: "Reply with OK",
            maxTokens: 8
        )
        return Date().timeIntervalSince(start)
    }
}

/// macOS Keychain generic password 存取，service/account 固定，不做 iCloud 同步
enum LLMKeychain {
    private static let service = "com.keygrow.macos.llm"
    private static let account = "api-key"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
    }

    /// 读取失败（除“不存在”外）会抛出可读错误；不存在返回 nil
    static func read() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw LLMError.keychain(message(for: status))
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ apiKey: String) throws {
        let data = Data(apiKey.utf8)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else {
            throw LLMError.keychain(message(for: status))
        }
        var item = baseQuery
        item[kSecValueData as String] = data
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw LLMError.keychain(message(for: addStatus))
        }
    }

    static func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw LLMError.keychain(message(for: status))
        }
    }

    private static func message(for status: OSStatus) -> String {
        (SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus \(status)"
    }
}
