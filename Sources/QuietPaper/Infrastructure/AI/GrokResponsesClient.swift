import Foundation

struct GrokResponsesClient {
    let apiKey: String
    let model: String
    let httpClient: HTTPRequestClient

    struct Response {
        let output: [[String: Any]]

        var text: String {
            output.filter { $0["type"] as? String == "message" }
                .compactMap { $0["content"] as? [[String: Any]] }
                .flatMap { $0 }
                .filter { $0["type"] as? String == "output_text" || $0["type"] as? String == "refusal" }
                .compactMap { ($0["text"] ?? $0["refusal"]) as? String }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var functionCalls: [[String: Any]] {
            output.filter { $0["type"] as? String == "function_call" }
        }
    }

    func respond(input: [[String: Any]], tool: [String: Any]? = nil) async throws -> Response {
        var body: [String: Any] = [
            "model": model,
            "input": input,
            "max_output_tokens": tool == nil ? 2048 : 4096,
            "reasoning": ["effort": "low"],
            "store": false
        ]
        if let tool {
            body["tools"] = [tool]
            body["parallel_tool_calls"] = false
            body["include"] = ["reasoning.encrypted_content"]
        }
        var request = URLRequest(url: URL(string: "https://api.x.ai/v1/responses")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 120

        let snapshot = try await httpClient.send(request)
        let parsed = (try? JSONSerialization.jsonObject(with: Data(snapshot.body.utf8))) as? [String: Any]
        if let error = parsed?["error"] as? [String: Any], let message = error["message"] as? String {
            throw RemoteAIError.apiError(.grok, snapshot.statusCode, message)
        }
        guard (200...299).contains(snapshot.statusCode) else {
            throw RemoteAIError.httpError(.grok, snapshot.statusCode)
        }
        guard parsed?["status"] as? String == "completed", let output = parsed?["output"] as? [[String: Any]] else {
            throw RemoteAIError.unexpectedResponse(.grok)
        }
        return Response(output: output)
    }
}
