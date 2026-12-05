import Foundation
import UIKit

struct ClaudeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Claude Messages API istemcisi (Swift için resmi SDK olmadığından düz HTTP).
/// Mesaj geçmişi ham JSON olarak tutulur ki thinking / tool_use blokları
/// API'ye değiştirilmeden geri gönderilebilsin.
final class ClaudeClient {
    static let model = "claude-opus-5-5"
    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    var apiKey: String

    init(apiKey: String) {
        self.apiKey = apiKey
    }

    /// Anahtarı token harcamadan doğrular (model listesini ister). Hata varsa mesajını döndürür.
    static func validate(key: String) async -> String? {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=1")!)
        request.timeoutInterval = 20
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return nil }
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let msg = (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(status)"
            return status == 401 ? "Bu anahtar geçersiz görünüyor. (\(msg))" : msg
        } catch {
            return "İnternete bağlanılamadı: \(error.localizedDescription)"
        }
    }

    func send(system: String,
              tools: [[String: Any]],
              messages: [[String: Any]],
              effort: String) async throws -> [String: Any] {
        let body: [String: Any] = [
            "model": Self.model,
            "max_tokens": 16000,
            "system": system,
            "tools": tools,
            "messages": messages,
            "output_config": ["effort": effort],
            // Güvenlik sınıflandırıcısı reddederse sunucu otomatik yedek modele geçer
            "fallbacks": "default"
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        var attempt = 0
        while true {
            attempt += 1
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

            if (200..<300).contains(status), let json {
                return json
            }
            // 429 / 5xx / 529 (aşırı yük) için kısa bekleyip tekrar dene
            if (status == 429 || status >= 500) && attempt < 3 {
                try await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                continue
            }
            let apiMessage = ((json?["error"] as? [String: Any])?["message"] as? String) ?? "HTTP \(status)"
            switch status {
            case 401: throw ClaudeError(message: "API anahtarı geçersiz. Ayarlardan kontrol et. (\(apiMessage))")
            case 429: throw ClaudeError(message: "Çok fazla istek / limit doldu. Biraz sonra dene. (\(apiMessage))")
            default: throw ClaudeError(message: apiMessage)
            }
        }
    }
}

extension UIImage {
    /// Görseli küçültüp JPEG base64'e çevirir (Claude'a göndermek için).
    func amcaJPEGBase64(maxSide: CGFloat = 1280) -> String? {
        let longest = max(size.width, size.height)
        let scale = longest > maxSide ? maxSide / longest : 1
        let newSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            self.draw(in: CGRect(origin: .zero, size: newSize))
        }
        return resized.jpegData(compressionQuality: 0.7)?.base64EncodedString()
    }
}
