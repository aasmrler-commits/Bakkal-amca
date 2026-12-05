import Foundation

/// Amca'nın beyni: Gemini (Google) ya da Claude (Anthropic).
enum AIProvider: String, CaseIterable, Identifiable {
    case gemini, claude

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        }
    }

    var keyAccount: String {
        switch self {
        case .gemini: return "gemini_api_key"
        case .claude: return Keychain.apiKeyAccount
        }
    }

    var keyPrefix: String {
        switch self {
        case .gemini: return "AIza"
        case .claude: return "sk-ant-"
        }
    }

    var keyPlaceholder: String { keyPrefix + "..." }

    var keyURL: URL {
        switch self {
        case .gemini: return URL(string: "https://aistudio.google.com/app/apikey")!
        case .claude: return URL(string: "https://platform.claude.com/settings/keys")!
        }
    }

    var keySteps: String {
        switch self {
        case .gemini:
            return "1. aistudio.google.com adresine Google hesabınla gir.\n2. \"Get API key\" → \"Create API key\".\n3. AIza… ile başlayan anahtarı kopyala, buraya yapıştır. (Ücretsiz kotası var.)"
        case .claude:
            return "1. platform.claude.com adresine gir ve hesap aç / giriş yap.\n2. Settings → API Keys → Create Key.\n3. sk-ant-… ile başlayan anahtarı kopyala, buraya yapıştır."
        }
    }

    private var builtInKey: String {
        switch self {
        case .gemini: return BuiltInSecrets.geminiAPIKey
        case .claude: return BuiltInSecrets.anthropicAPIKey
        }
    }

    /// Kayıtlı (veya derlemeye gömülü) anahtar.
    var key: String? {
        if let k = Keychain.get(keyAccount), !k.isEmpty { return k }
        return builtInKey.isEmpty ? nil : builtInKey
    }

    static var current: AIProvider {
        get { AIProvider(rawValue: UserDefaults.standard.string(forKey: "provider") ?? "") ?? .gemini }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "provider") }
    }

    /// Seçili sağlayıcının anahtarı yoksa, anahtarı olan diğerine geç.
    static var usable: AIProvider? {
        if current.key != nil { return current }
        return allCases.first { $0.key != nil }
    }

    /// Anahtarı doğrular; hata varsa açıklamasını döndürür.
    func validate(_ key: String) async -> String? {
        switch self {
        case .claude: return await ClaudeClient.validate(key: key)
        case .gemini: return await GeminiClient.validateAndPickModels(key: key)
        }
    }
}
