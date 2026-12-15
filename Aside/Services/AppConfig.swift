import Foundation
import Security

/// Model choices live in UserDefaults; the API key lives in the Keychain.
nonisolated enum AppConfig {
    nonisolated enum Key {
        static let transcription = "model.transcription"
        static let fast = "model.fast"
        static let deep = "model.deep"
    }

    nonisolated enum Default {
        static let transcription = "gpt-transcribe"
        /// Per-entry work: title, summary, highlights, filing into themes.
        static let fast = "gpt-6-luna"
        /// Cross-entry work: theme notes and answering questions.
        static let deep = "gpt-6.2-sol"
        static let embedding = "text-embedding-3-small"
    }

    static var transcriptionModel: String { value(Key.transcription, Default.transcription) }
    static var fastModel: String { value(Key.fast, Default.fast) }
    static var deepModel: String { value(Key.deep, Default.deep) }
    static var embeddingModel: String { Default.embedding }

    static var apiKey: String? {
        get { Keychain.get("openai_api_key") }
        set { Keychain.set(newValue, for: "openai_api_key") }
    }

    static var hasAPIKey: Bool { !(apiKey ?? "").isEmpty }

    private static func value(_ key: String, _ fallback: String) -> String {
        let stored = UserDefaults.standard.string(forKey: key)?.trimmingCharacters(in: .whitespaces) ?? ""
        return stored.isEmpty ? fallback : stored
    }
}

nonisolated enum Keychain {
    private static let service = "com.theoluo.journal"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, for account: String) {
        var item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(item as CFDictionary)
        guard let value, !value.isEmpty else { return }
        item[kSecValueData as String] = Data(value.utf8)
        // Readable while the phone is locked, so an entry can finish processing in the background.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}
