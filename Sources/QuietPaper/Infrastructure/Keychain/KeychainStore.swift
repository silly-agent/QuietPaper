import Foundation
import Security

/// Grok 使用 macOS 钥匙串，DeepSeek 沿用已有的本地缓存和迁移路径。
struct KeychainStore: Sendable {
    var service: AIService = .deepSeek
    private let localDefaultsKey = "deepseek_api_key_local"

    func set(value: String) throws {
        guard let data = value.data(using: .utf8) else { throw KeychainError.invalidData }
        if service == .deepSeek {
            UserDefaults.standard.set(value, forKey: localDefaultsKey)
            return
        }

        let attributes = [kSecValueData: data] as CFDictionary
        let status = SecItemUpdate(query as CFDictionary, attributes)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData] = data
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.unexpectedStatus(addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func get() -> String? {
        if service == .deepSeek,
           let cached = UserDefaults.standard.string(forKey: localDefaultsKey), !cached.isEmpty {
            return cached
        }
        var query = query
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        guard let value = String(data: data, encoding: .utf8), !value.isEmpty else { return nil }
        if service == .deepSeek { UserDefaults.standard.set(value, forKey: localDefaultsKey) }
        return value
    }

    /// 清除本地缓存。旧钥匙串项目保留，便于旧版本继续使用。
    func delete() throws {
        if service == .deepSeek {
            UserDefaults.standard.removeObject(forKey: localDefaultsKey)
        } else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw KeychainError.unexpectedStatus(status)
            }
        }
    }

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service == .grok ? "com.quietpaper.grok" : "com.quietpaper.deepseek",
            kSecAttrAccount: service == .grok ? "xai_api_key" : "deepseek_api_key"
        ]
    }
}

enum KeychainError: LocalizedError {
    case invalidData
    case unexpectedStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidData:
            "无法将 API Key 编码为 UTF-8"
        case .unexpectedStatus(let status):
            "Keychain 操作失败（状态码：\(status)）"
        }
    }
}
