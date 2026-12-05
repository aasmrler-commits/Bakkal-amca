import Foundation
import UIKit

/// Google Gemini API istemcisi (REST, v1beta).
/// Model yanıtlarındaki `content` nesnesi (thoughtSignature dahil) değiştirilmeden
/// geçmişe eklenir; böylece araç çağrılı çok adımlı sohbetler bozulmaz.
final class GeminiClient {
    static let base = "https://generativelanguage.googleapis.com/v1beta"

    let apiKey: String
    init(apiKey: String) { self.apiKey = apiKey }

    // MARK: - Model seçimi

    enum Tier: String { case fast, smart }

    static var tier: Tier {
        Tier(rawValue: UserDefaults.standard.string(forKey: "gemini.tier") ?? "") ?? .fast
    }

    static var chatModel: String {
        let d = UserDefaults.standard
        switch tier {
        case .fast: return d.string(forKey: "gemini.model.flash") ?? "gemini-2.5-flash"
        case .smart: return d.string(forKey: "gemini.model.pro") ?? d.string(forKey: "gemini.model.flash") ?? "gemini-2.5-pro"
        }
    }

    static var imageModel: String? { UserDefaults.standard.string(forKey: "gemini.model.image") }

    /// "gemini-3.1-flash-preview" → (3.1, "flash", preview: true)
    private static func parse(_ name: String) -> (version: Double, family: String, preview: Bool)? {
        let parts = name.split(separator: "-").map(String.init)
        guard parts.count >= 3, parts[0] == "gemini", let v = Double(parts[1]) else { return nil }
        return (v, parts[2], name.contains("preview") || name.contains("exp"))
    }

    private static func best(_ names: [String], family: String, mustContain: String? = nil, exclude: [String]) -> String? {
        names
            .filter { n in
                guard let p = parse(n), p.family == family else { return false }
                if let m = mustContain, !n.contains(m) { return false }
                return !exclude.contains { n.contains($0) }
            }
            .max { a, b in
                let pa = parse(a)!, pb = parse(b)!
                if pa.version != pb.version { return pa.version < pb.version }
                if pa.preview != pb.preview { return pa.preview }      // aynı sürümde kararlı olan önde
                return a.count > b.count                                 // daha kısa (genel) ad önde
            }
    }

    /// Anahtarı doğrular, hesabın erişebildiği en yeni Flash / Pro / görsel modellerini seçip kaydeder.
    static func validateAndPickModels(key: String) async -> String? {
        var request = URLRequest(url: URL(string: "\(base)/models?pageSize=1000")!)
        request.timeoutInterval = 20
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard (200..<300).contains(status) else {
                let msg = (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(status)"
                return (status == 400 || status == 403) ? "Bu Gemini anahtarı geçersiz görünüyor. (\(msg))" : msg
            }
            let models = (json?["models"] as? [[String: Any]] ?? [])
                .filter { ($0["supportedGenerationMethods"] as? [String] ?? []).contains("generateContent") }
                .compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }

            let chatExclude = ["lite", "image", "tts", "audio", "live", "embedding", "computer", "robotics", "thinking", "learnlm", "native"]
            let d = UserDefaults.standard
            if let f = best(models, family: "flash", exclude: chatExclude) { d.set(f, forKey: "gemini.model.flash") }
            if let p = best(models, family: "pro", exclude: chatExclude) { d.set(p, forKey: "gemini.model.pro") }
            if let i = best(models, family: "flash", mustContain: "image", exclude: ["tts", "audio", "live"])
                ?? best(models, family: "pro", mustContain: "image", exclude: ["tts", "audio", "live"]) {
                d.set(i, forKey: "gemini.model.image")
            }
            return nil
        } catch {
            return "İnternete bağlanılamadı: \(error.localizedDescription)"
        }
    }

    // MARK: - İstek

    func generate(model: String, body: [String: Any]) async throws -> [String: Any] {
        let escaped = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        var request = URLRequest(url: URL(string: "\(Self.base)/models/\(escaped):generateContent")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        var attempt = 0
        while true {
            attempt += 1
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if (200..<300).contains(status), let json { return json }
            if (status == 429 || status >= 500) && attempt < 3 {
                try await Task.sleep(nanoseconds: UInt64(attempt) * 2_000_000_000)
                continue
            }
            let msg = (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(status)"
            switch status {
            case 400 where msg.lowercased().contains("api key"), 401, 403:
                throw ClaudeError(message: "Gemini anahtarı geçersiz ya da yetkisiz. Ayarlardan kontrol et. (\(msg))")
            case 429:
                throw ClaudeError(message: "Gemini kotası doldu, biraz sonra dene. (\(msg))")
            case 404:
                throw ClaudeError(message: "Model bulunamadı (\(model)). Ayarlar'dan anahtarı yeniden kaydet, modeller güncellensin.")
            default:
                throw ClaudeError(message: "Gemini: \(msg)")
            }
        }
    }

    /// Yanıttan ilk adayın içeriğini çıkarır; engellenmişse açıklayıcı hata verir.
    static func content(of response: [String: Any]) throws -> [String: Any] {
        let candidate = (response["candidates"] as? [[String: Any]])?.first
        if let content = candidate?["content"] as? [String: Any], content["parts"] != nil {
            var c = content
            c["role"] = "model"
            return c
        }
        if let reason = (response["promptFeedback"] as? [String: Any])?["blockReason"] as? String {
            throw ClaudeError(message: "Gemini bu isteği engelledi (\(reason)).")
        }
        if let finish = candidate?["finishReason"] as? String, finish != "STOP" {
            throw ClaudeError(message: "Gemini yanıt vermedi (\(finish)).")
        }
        return ["role": "model", "parts": [["text": ""]]]
    }

    // MARK: - Yardımcı çağrılar

    /// Google Arama ile desteklenen tek seferlik cevap (web_search aracı için).
    func groundedSearch(_ query: String) async throws -> String {
        let body: [String: Any] = [
            "contents": [["role": "user", "parts": [["text": "Şu konuyu Google'da araştır ve güncel, kısa ve kaynaklı bir özet ver (Türkçe): \(query)"]]]],
            "tools": [["googleSearch": [String: Any]()]]
        ]
        let response = try await generate(model: Self.chatModel, body: body)
        let content = try Self.content(of: response)
        let text = (content["parts"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
        var sources: [String] = []
        if let meta = (response["candidates"] as? [[String: Any]])?.first?["groundingMetadata"] as? [String: Any],
           let chunks = meta["groundingChunks"] as? [[String: Any]] {
            sources = chunks.compactMap { ($0["web"] as? [String: Any])?["title"] as? String }
        }
        return text + (sources.isEmpty ? "" : "\nKaynaklar: " + sources.prefix(5).joined(separator: ", "))
    }

    /// Metinden resim üretir.
    func drawImage(prompt: String) async throws -> UIImage {
        guard let model = Self.imageModel else {
            throw ClaudeError(message: "Bu Gemini anahtarıyla resim çizen model bulunamadı.")
        }
        let body: [String: Any] = [
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "generationConfig": ["responseModalities": ["TEXT", "IMAGE"]]
        ]
        let response = try await generate(model: model, body: body)
        let parts = try Self.content(of: response)["parts"] as? [[String: Any]] ?? []
        for part in parts {
            let inline = (part["inlineData"] ?? part["inline_data"]) as? [String: Any]
            if let b64 = inline?["data"] as? String, let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                return img
            }
        }
        throw ClaudeError(message: "Resim üretilemedi, tarifi biraz değiştirip tekrar dene.")
    }
}
