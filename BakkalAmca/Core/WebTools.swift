import Foundation
import CoreLocation

/// Anahtar gerektirmeyen internet araçları: hava durumu (Open-Meteo), döviz (Frankfurter), sayfa okuma.
enum WebTools {

    private static func getJSON(_ url: URL) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: req)
        guard ((response as? HTTPURLResponse)?.statusCode ?? 0) < 300,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ClaudeError(message: "Servis cevap vermedi (\(url.host ?? "")).")
        }
        return json
    }

    // MARK: - Hava durumu

    private static func describe(code: Int) -> String {
        switch code {
        case 0: return "açık"
        case 1, 2: return "parçalı bulutlu"
        case 3: return "kapalı"
        case 45, 48: return "sisli"
        case 51, 53, 55, 56, 57: return "çiseleyen yağmur"
        case 61, 63, 80, 81: return "yağmurlu"
        case 65, 82: return "kuvvetli yağmurlu"
        case 66, 67: return "dondurucu yağmur"
        case 71, 73, 75, 77, 85, 86: return "karlı"
        case 95, 96, 99: return "gök gürültülü fırtına"
        default: return "değişken"
        }
    }

    static func weather(place: String?, location: CLLocation?) async throws -> String {
        var coord = location?.coordinate
        var placeName = "bulunduğun yer"
        if let place, !place.isEmpty {
            guard let p = try? await CLGeocoder().geocodeAddressString(place).first, let loc = p.location else {
                throw ClaudeError(message: "'\(place)' haritada bulunamadı.")
            }
            coord = loc.coordinate
            placeName = [p.locality, p.administrativeArea, p.country].compactMap { $0 }.first ?? place
        } else if let location, let address = await LocationService.address(for: location) {
            placeName = address
        }
        guard let c = coord else { throw ClaudeError(message: "Konum yok; bir şehir adı söyle ya da konum iznini aç.") }

        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", c.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", c.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "4")
        ]
        let json = try await getJSON(comps.url!)
        var lines = ["Yer: \(placeName)"]
        if let cur = json["current"] as? [String: Any] {
            let t = (cur["temperature_2m"] as? NSNumber)?.doubleValue ?? 0
            let feels = (cur["apparent_temperature"] as? NSNumber)?.doubleValue ?? t
            let hum = (cur["relative_humidity_2m"] as? NSNumber)?.intValue ?? 0
            let wind = (cur["wind_speed_10m"] as? NSNumber)?.doubleValue ?? 0
            let code = (cur["weather_code"] as? NSNumber)?.intValue ?? -1
            lines.append(String(format: "Şu an: %.0f°C (hissedilen %.0f°C), %@, nem %%%d, rüzgâr %.0f km/s",
                                t, feels, describe(code: code), hum, wind))
        }
        if let daily = json["daily"] as? [String: Any],
           let days = daily["time"] as? [String],
           let maxs = daily["temperature_2m_max"] as? [NSNumber],
           let mins = daily["temperature_2m_min"] as? [NSNumber],
           let codes = daily["weather_code"] as? [NSNumber] {
            let rain = daily["precipitation_probability_max"] as? [NSNumber] ?? []
            let uv = daily["uv_index_max"] as? [NSNumber] ?? []
            for i in 0..<min(days.count, maxs.count, mins.count, codes.count) {
                let r = i < rain.count ? " yağış ihtimali %\(rain[i].intValue)" : ""
                let u = i < uv.count ? String(format: ", UV %.0f", uv[i].doubleValue) : ""
                lines.append("\(days[i]): \(describe(code: codes[i].intValue)), \(mins[i].intValue)–\(maxs[i].intValue)°C,\(r)\(u)")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Döviz

    static func exchange(from: String, to: String, amount: Double) async throws -> String {
        let f = from.uppercased(), t = to.uppercased()
        let urls = [
            "https://api.frankfurter.dev/v1/latest?base=\(f)&symbols=\(t)",
            "https://api.frankfurter.app/latest?from=\(f)&to=\(t)"
        ]
        var lastError: Error = ClaudeError(message: "Kur alınamadı")
        for u in urls {
            guard let url = URL(string: u) else { continue }
            do {
                let json = try await getJSON(url)
                guard let rate = ((json["rates"] as? [String: Any])?[t] as? NSNumber)?.doubleValue else {
                    throw ClaudeError(message: "\(f)/\(t) kuru bulunamadı (desteklenmeyen para birimi olabilir).")
                }
                let date = json["date"] as? String ?? ""
                return String(format: "%.2f %@ = %.4f %@ (1 %@ = %.4f %@, Avrupa Merkez Bankası, %@). Altın ve kripto için web_search kullan.",
                              amount, f, amount * rate, t, f, rate, t, date)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - Arama (anahtarsız: DuckDuckGo + Wikipedia)

    private static func stripTags(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (k, v) in ["&amp;": "&", "&quot;": "\"", "&#x27;": "'", "&#39;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "] {
            t = t.replacingOccurrences(of: k, with: v)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func search(_ query: String) async throws -> String {
        var comps = URLComponents(string: "https://html.duckduckgo.com/html/")!
        comps.queryItems = [.init(name: "q", value: query), .init(name: "kl", value: "tr-tr")]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 20
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                     forHTTPHeaderField: "User-Agent")
        var results: [String] = []
        if let (data, _) = try? await URLSession.shared.data(for: req) {
            let html = String(decoding: data, as: UTF8.self)
            let blocks = html.components(separatedBy: "class=\"result__body").dropFirst()
            for block in blocks.prefix(6) {
                func grab(_ pattern: String) -> String? {
                    guard let r = block.range(of: pattern, options: .regularExpression) else { return nil }
                    return String(block[r])
                }
                guard let a = grab("class=\"result__a\"[^>]*>[\\s\\S]*?</a>") else { continue }
                let title = stripTags(a.replacingOccurrences(of: "^[^>]*>", with: "", options: .regularExpression))
                var link = ""
                if let h = grab("href=\"[^\"]+\"") {
                    link = String(h.dropFirst(6).dropLast())
                    if let u = URLComponents(string: link.hasPrefix("//") ? "https:" + link : link),
                       let real = u.queryItems?.first(where: { $0.name == "uddg" })?.value {
                        link = real
                    }
                }
                let snippet = grab("class=\"result__snippet\"[^>]*>[\\s\\S]*?</a>").map {
                    stripTags($0.replacingOccurrences(of: "^[^>]*>", with: "", options: .regularExpression))
                } ?? ""
                results.append("• \(title)\n  \(snippet)\n  \(link)")
            }
        }
        if results.isEmpty {
            return try await wikipedia(query)
        }
        return "Arama sonuçları (\(query)):\n" + results.joined(separator: "\n") +
            "\nDaha fazla ayrıntı için web_fetch ile bir bağlantıyı okuyabilirsin."
    }

    static func wikipedia(_ query: String, lang: String = "tr") async throws -> String {
        var comps = URLComponents(string: "https://\(lang).wikipedia.org/w/api.php")!
        comps.queryItems = [.init(name: "action", value: "query"), .init(name: "list", value: "search"),
                            .init(name: "srsearch", value: query), .init(name: "srlimit", value: "3"),
                            .init(name: "format", value: "json"), .init(name: "utf8", value: "1")]
        let json = try await getJSON(comps.url!)
        let hits = ((json["query"] as? [String: Any])?["search"] as? [[String: Any]] ?? []).compactMap { $0["title"] as? String }
        guard let first = hits.first else { return "'\(query)' için sonuç bulunamadı." }
        let title = first.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? first
        var out = "Wikipedia: \(first)"
        if let url = URL(string: "https://\(lang).wikipedia.org/api/rest_v1/page/summary/\(title)"),
           let summary = try? await getJSON(url), let extract = summary["extract"] as? String {
            out += "\n" + extract
        }
        if hits.count > 1 { out += "\nİlgili: " + hits.dropFirst().joined(separator: ", ") }
        return out
    }

    // MARK: - Sayfa okuma

    static func fetchPage(_ urlString: String) async throws -> String {
        guard let url = URL(string: urlString), url.scheme?.hasPrefix("http") == true else {
            throw ClaudeError(message: "Geçersiz adres")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
                     forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        var html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        for tag in ["script", "style", "noscript", "svg", "head"] {
            html = html.replacingOccurrences(of: "<\(tag)[^>]*>[\\s\\S]*?</\(tag)>", with: " ",
                                             options: [.regularExpression, .caseInsensitive])
        }
        html = html.replacingOccurrences(of: "<(br|p|div|li|h[1-6]|tr)[^>]*>", with: "\n", options: [.regularExpression, .caseInsensitive])
        html = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'"]
        for (k, v) in entities { html = html.replacingOccurrences(of: k, with: v) }
        html = html.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        html = html.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n", options: .regularExpression)
        let text = html.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix(15000))
    }
}
