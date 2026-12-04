import Foundation

enum SmartPracticeSource: String, CaseIterable, Sendable {
    case algorithm
    case llm

    var title: String {
        switch self {
        case .algorithm: return "算法"
        case .llm: return "LLM"
        }
    }
}

struct LLMConfiguration: Equatable, Sendable {
    var baseURL: String
    var modelName: String
    var apiKey: String

    init(baseURL: String, modelName: String, apiKey: String) {
        self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.modelName = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 校验配置并解析出 chat completions 端点；baseURL 已以 /chat/completions 结尾时不重复追加
    func endpointURL() throws -> URL {
        guard !modelName.isEmpty else { throw LLMError.emptyModelName }
        guard let url = URL(string: baseURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            throw LLMError.invalidBaseURL
        }
        if url.path.hasSuffix("/chat/completions") { return url }
        let trimmed = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard let endpoint = URL(string: trimmed + "/chat/completions") else {
            throw LLMError.invalidBaseURL
        }
        return endpoint
    }
}

enum LLMError: LocalizedError, Equatable {
    case invalidBaseURL
    case emptyModelName
    case network(String)
    case httpError(status: Int, message: String)
    case emptyResponse
    case invalidResponse
    case keychain(String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "Base URL 无效，必须是包含主机名的 http/https 地址"
        case .emptyModelName:
            return "模型名称不能为空"
        case .network(let detail):
            return "网络请求失败：\(detail)"
        case .httpError(let status, let message):
            return "请求失败（HTTP \(status)）：\(message)"
        case .emptyResponse:
            return "模型未返回内容"
        case .invalidResponse:
            return "无法解析服务器响应"
        case .keychain(let detail):
            return "无法访问钥匙串：\(detail)"
        }
    }
}

final class LLMClient: Sendable {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: config)
    }

    init(session: URLSession) {
        self.session = session
    }

    func complete(
        configuration: LLMConfiguration,
        systemPrompt: String,
        userPrompt: String,
        maxTokens: Int,
        temperature: Double = 0.7
    ) async throws -> String {
        let endpoint = try configuration.endpointURL()
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !configuration.apiKey.isEmpty {
            request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")
        }
        let payload = ChatRequest(
            model: configuration.modelName,
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: userPrompt)
            ],
            maxTokens: maxTokens,
            temperature: temperature,
            // DeepSeek 默认思考可能耗尽 token，导致连通性测试或结构化短文没有最终 content
            thinking: endpoint.host == "api.deepseek.com" ? .init(type: "disabled") : nil
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LLMError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw LLMError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw LLMError.httpError(status: http.statusCode, message: Self.errorMessage(from: data))
        }
        guard let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data) else {
            throw LLMError.invalidResponse
        }
        guard let content = decoded.choices.first?.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LLMError.emptyResponse
        }
        return content
    }

    /// 优先提取 OpenAI 风格 error.message，否则回退到截断后的原始正文
    private static func errorMessage(from data: Data) -> String {
        struct ErrorBody: Decodable {
            struct APIError: Decodable { let message: String? }
            let error: APIError?
        }
        if let decoded = try? JSONDecoder().decode(ErrorBody.self, from: data),
           let message = decoded.error?.message, !message.isEmpty {
            return String(message.prefix(300))
        }
        let body = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? "无错误详情" : String(body.prefix(300))
    }
}

private struct ChatRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }
    struct Thinking: Encodable {
        let type: String
    }
    let model: String
    let messages: [Message]
    let maxTokens: Int
    let temperature: Double
    let thinking: Thinking?

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature, thinking
        case maxTokens = "max_tokens"
    }
}

private struct ChatResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message
    }
    let choices: [Choice]
}
