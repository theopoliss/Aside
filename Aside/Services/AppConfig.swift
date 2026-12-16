import Foundation

nonisolated enum AppConfig {
    static let consentKey = "aside.cloudAIConsent.v1"
    static let transcriptionModel = "gpt-transcribe"
    static let fastModel = "gpt-6-luna"
    static let deepModel = fastModel
    static let embeddingModel = "text-embedding-3-small"

    static var serviceURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "AsideAPIBaseURL") as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        return url
    }

    static var processingEnabled: Bool {
        !Launch.isDemo && serviceURL != nil && UserDefaults.standard.bool(forKey: consentKey)
    }
}
