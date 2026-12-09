import Foundation

enum GrokIntegrationCheck {
    static func run() async throws {
        let httpClient = HTTPRequestClient(maximumResponseBytes: 64_000) { request in
            precondition(request.url?.absoluteString == "https://api.x.ai/v1/responses")
            precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key")
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
            precondition(body?["model"] as? String == "grok-4.7")
            precondition(body?["store"] as? Bool == false)
            precondition(body?["messages"] == nil && body?["thinking"] == nil)
            let input = body?["input"] as? [[String: Any]] ?? []
            let output: String

            if let latest = input.last, latest["type"] as? String == "function_call_output" {
                precondition(latest["call_id"] as? String == "call-check")
                precondition((latest["output"] as? String)?.contains("42") == true)
                precondition(input.contains { $0["encrypted_content"] as? String == "fixture-reasoning" })
                precondition(input.contains { $0["id"] as? String == "fc-check" })
                output = #"[{"type":"message","content":[{"type":"output_text","text":"查询到 42。"}]}]"#
            } else if let tools = body?["tools"] as? [[String: Any]] {
                precondition(body?["parallel_tool_calls"] as? Bool == false)
                precondition(tools.first?["name"] as? String == "execute_database_command")
                precondition(tools.first?["function"] == nil)
                output = #"""
                    [{"type":"reasoning","encrypted_content":"fixture-reasoning","summary":[]},
                     {"type":"function_call","id":"fc-check","call_id":"call-check","name":"execute_database_command",
                      "arguments":"{\"command\":\"SELECT 42 AS answer\",\"explanation\":\"读取测试结果\"}"}]
                    """#
            } else {
                precondition(input.last?["role"] as? String == "user")
                precondition((input.last?["content"] as? String)?.contains("答案是 42") == true)
                output = #"[{"type":"message","content":[{"type":"output_text","text":"答案是 42。"}]}]"#
            }

            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data("{\"status\":\"completed\",\"output\":\(output)}".utf8).write(to: file)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (file, response)
        }

        let provider = RemoteNoteAIProvider(service: .grok, apiKey: "fixture-key", model: "grok-4.7", httpClient: httpClient)
        let note = NoteSearchResult(
            noteID: UUID(), projectID: UUID(), moduleID: UUID(), projectName: "测试", moduleName: "笔记",
            noteTitle: "答案", excerpt: "答案是 42", updatedAt: Date(), isProjectRoot: true
        )
        let answer = try await provider.answer(question: "答案是什么？", context: [NoteExcerpt(result: note)])
        precondition(provider.networkHost == "api.x.ai" && answer.text == "答案是 42。" && answer.sources == [note])

        let agent = DatabaseAIAgent(service: .grok, apiKey: "fixture-key", model: "grok-4.7", httpClient: httpClient)
        let plan = try await agent.plan(question: "查测试值", kind: .sqlite, connectionSummary: "测试库", schema: "", history: [])
        precondition(plan.command == "SELECT 42 AS answer")
        let result = DatabaseQueryResult(columns: ["answer"], rows: [["42"]], affectedRows: nil, duration: 0, message: "")
        let reply = try await agent.complete(context: plan.context!, result: result)
        precondition(reply.content == "查询到 42。" && reply.command == nil)
        print("Quiet Paper Grok note and database tool round-trip checks passed")
    }
}
