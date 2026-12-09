import Foundation

private struct NoteChatResponse: Decodable {
    let choices: [Choice]?
    let error: APIError?

    struct Choice: Decodable {
        let message: Message
    }

    struct Message: Decodable {
        let content: String?
    }

    struct APIError: Decodable {
        let message: String
    }
}

// MARK: - Provider

struct RemoteNoteAIProvider: AIProvider {
    let service: AIService
    let apiKey: String
    let model: String
    let httpClient: HTTPRequestClient

    init(service: AIService,
         apiKey: String,
         model: String,
         httpClient: HTTPRequestClient = HTTPRequestClient()) {
        self.service = service
        self.apiKey = apiKey
        self.model = model
        self.httpClient = httpClient
    }

    var name: String { service.modelName(model) }
    var networkHost: String? { service.host }

    func answer(question: String, context: [NoteExcerpt]) async throws -> GroundedAnswer {
        guard !context.isEmpty else {
            return GroundedAnswer(
                text: "没有在现有笔记中找到足够依据。可以换一个更精确的关键词，或扩大搜索范围。",
                sources: []
            )
        }

        let sources = context.map(\.result)
        let messages = [
            ["role": "system", "content": Self.systemPrompt],
            ["role": "user", "content": Self.buildUserMessage(question: question, excerpts: context)]
        ]
        if service == .grok {
            let client = GrokResponsesClient(apiKey: apiKey, model: model, httpClient: httpClient)
            let response = try await client.respond(input: messages)
            guard !response.text.isEmpty else { throw RemoteAIError.emptyContent(.grok) }
            return GroundedAnswer(text: response.text, sources: sources)
        }

        let body: [String: Any] = [
            "model": model,
            "messages": messages,
            "temperature": 0.3,
            "thinking": ["type": "disabled"],
            "max_tokens": 2048,
            "stream": false
        ]

        let bodyData = try JSONSerialization.data(withJSONObject: body)

        var request = URLRequest(url: service.completionsURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = bodyData
        request.timeoutInterval = 60

        let response = try await httpClient.send(request)

        let decoded = try? JSONDecoder().decode(NoteChatResponse.self, from: Data(response.body.utf8))
        if let apiError = decoded?.error {
            throw RemoteAIError.apiError(service, response.statusCode, apiError.message)
        }
        guard (200...299).contains(response.statusCode) else {
            throw RemoteAIError.httpError(service, response.statusCode)
        }
        guard let decoded else { throw RemoteAIError.unexpectedResponse(service) }

        guard let text = decoded.choices?.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            throw RemoteAIError.emptyContent(service)
        }

        return GroundedAnswer(text: text, sources: sources)
    }

    // MARK: - Prompt Helpers

    private static let systemPrompt = """
        你是一个帮助用户基于已有笔记回答问题的助手。请仅根据下方提供的笔记片段回答问题。\
        如果笔记中没有足够信息，请如实说明，不要编造。请用中文回答。

        回答要求：
        - 引用具体笔记时，使用"根据《笔记标题》中的记录…"的格式。
        - 不要编造笔记中不存在的信息。
        - 回答末尾不需要列出引用来源，系统会自动附带来源链接。
        """

    private static func buildUserMessage(question: String, excerpts: [NoteExcerpt]) -> String {
        let contextBlocks = excerpts.enumerated().map { index, excerpt in
            let result = excerpt.result
            return "---\n\(index + 1). 《\(result.noteTitle)》（\(result.path)）\n   \(result.excerpt)"
        }.joined(separator: "\n")

        return """
            问题：\(question)

            相关笔记片段：
            \(contextBlocks)

            （共 \(excerpts.count) 个相关片段）
            """
    }

}

enum RemoteAIError: LocalizedError {
    case httpError(AIService, Int)
    case apiError(AIService, Int, String)
    case unexpectedResponse(AIService)
    case emptyContent(AIService)

    var errorDescription: String? {
        switch self {
        case .httpError(let service, let code):
            code == 401 ? "\(service.name) API Key 无效，请在设置中检查" : "\(service.name) 返回 HTTP \(code)，请稍后重试"
        case .apiError(let service, let code, let message):
            code == 401 ? "\(service.name) API Key 无效，请在设置中检查" : "\(service.name) API 错误：\(message)"
        case .unexpectedResponse(let service):
            "无法解析 \(service.name) 响应，请稍后重试"
        case .emptyContent(let service):
            "\(service.name) 返回了空的回答内容"
        }
    }
}
