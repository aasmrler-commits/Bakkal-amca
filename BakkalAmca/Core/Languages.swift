import Foundation

struct AmcaLanguage: Identifiable, Hashable {
    let code: String   // konuşma tanıma için BCP-47 kodu
    let name: String
    let flag: String
    var id: String { code }
}

enum Languages {
    static let all: [AmcaLanguage] = [
        .init(code: "tr-TR", name: "Türkçe", flag: "🇹🇷"),
        .init(code: "en-US", name: "English", flag: "🇺🇸"),
        .init(code: "de-DE", name: "Deutsch", flag: "🇩🇪"),
        .init(code: "fr-FR", name: "Français", flag: "🇫🇷"),
        .init(code: "es-ES", name: "Español", flag: "🇪🇸"),
        .init(code: "it-IT", name: "Italiano", flag: "🇮🇹"),
        .init(code: "ru-RU", name: "Русский", flag: "🇷🇺"),
        .init(code: "ar-SA", name: "العربية", flag: "🇸🇦"),
        .init(code: "fa-IR", name: "فارسی", flag: "🇮🇷"),
        .init(code: "nl-NL", name: "Nederlands", flag: "🇳🇱"),
        .init(code: "ja-JP", name: "日本語", flag: "🇯🇵"),
        .init(code: "zh-CN", name: "中文", flag: "🇨🇳"),
        .init(code: "ko-KR", name: "한국어", flag: "🇰🇷")
    ]

    static var defaultLanguage: AmcaLanguage { all[0] }

    /// "tr", "tr-TR", "Türkçe", "turkish", "english" gibi girdileri eşleştirir.
    static func find(_ raw: String) -> AmcaLanguage? {
        let s = raw.lowercased().trimmingCharacters(in: .whitespaces)
        if let exact = all.first(where: { $0.code.lowercased() == s }) { return exact }
        if let prefix = all.first(where: { $0.code.lowercased().hasPrefix(s.prefix(2)) && s.count <= 3 }) { return prefix }
        let aliases: [String: String] = [
            "turkish": "tr-TR", "türkçe": "tr-TR", "turkce": "tr-TR",
            "english": "en-US", "ingilizce": "en-US",
            "german": "de-DE", "almanca": "de-DE",
            "french": "fr-FR", "fransızca": "fr-FR",
            "spanish": "es-ES", "ispanyolca": "es-ES", "İspanyolca": "es-ES",
            "italian": "it-IT", "italyanca": "it-IT",
            "russian": "ru-RU", "rusça": "ru-RU",
            "arabic": "ar-SA", "arapça": "ar-SA",
            "persian": "fa-IR", "farsça": "fa-IR",
            "dutch": "nl-NL", "felemenkçe": "nl-NL", "hollandaca": "nl-NL",
            "japanese": "ja-JP", "japonca": "ja-JP",
            "chinese": "zh-CN", "çince": "zh-CN",
            "korean": "ko-KR", "korece": "ko-KR"
        ]
        if let code = aliases[s] { return all.first { $0.code == code } }
        return all.first { $0.name.lowercased() == s }
    }
}
