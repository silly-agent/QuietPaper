import Foundation

enum AIService: String, CaseIterable, Identifiable, Sendable {
    case deepSeek
    case grok

    static let selectionKey = "remote_ai_service"

    var id: Self { self }
    var name: String { self == .grok ? "Grok" : "DeepSeek" }
    var host: String { self == .grok ? "api.x.ai" : "api.deepseek.com" }
    var environmentKey: String { self == .grok ? "XAI_API_KEY" : "DEEPSEEK_API_KEY" }
    var modelKey: String { self == .grok ? "grok_model" : "deepseek_model" }

    var models: [String] {
        switch self {
        case .deepSeek: ["deepseek-v4-flash", "deepseek-v4-pro"]
        case .grok: ["grok-4.7", "grok-4.6"]
        }
    }

    func modelName(_ model: String) -> String {
        switch model {
        case "deepseek-v4-flash": "DeepSeek V4 Flash"
        case "deepseek-v4-pro": "DeepSeek V4 Pro"
        case "grok-4.6": "Grok 4.6"
        default: "Grok 4.7"
        }
    }

    static var selected: Self {
        UserDefaults.standard.string(forKey: selectionKey).flatMap(Self.init(rawValue:)) ?? .deepSeek
    }

    var storedModel: String {
        let stored = UserDefaults.standard.string(forKey: modelKey)
        return models.first { $0 == stored } ?? models[0]
    }

    var environmentAPIKey: String? {
        ProcessInfo.processInfo.environment[environmentKey]?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var apiKey: String? {
        if let key = environmentAPIKey, !key.isEmpty { return key }
        guard let key = KeychainStore(service: self).get()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }

    var completionsURL: URL {
        URL(string: "https://\(host)/v1/chat/completions")!
    }
}
