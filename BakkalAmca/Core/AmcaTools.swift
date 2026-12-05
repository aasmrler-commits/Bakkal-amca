import Foundation
import UIKit

/// Claude'a tanıtılan araçlar (telefon kontrol komutları).
enum AmcaTools {
    private static func tool(_ name: String, _ description: String,
                             _ properties: [String: Any] = [:], required: [String] = []) -> [String: Any] {
        [
            "name": name,
            "description": description,
            "input_schema": [
                "type": "object",
                "properties": properties,
                "required": required
            ] as [String: Any]
        ]
    }

    private static func str(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
    private static func bool(_ d: String) -> [String: Any] { ["type": "boolean", "description": d] }
    private static func num(_ d: String) -> [String: Any] { ["type": "number", "description": d] }

    static let all: [[String: Any]] = [
        tool("set_alarm",
             "Gerçek alarm kurar (iOS 26+ sessiz modda da çalar). 'Yarın 7'de uyandır', 'hafta içi her gün 6:45 alarm kur' gibi.",
             ["time": str("24 saat formatında saat, örn. 07:30"),
              "label": str("Alarm çaldığında görünecek kısa not"),
              "date": str("İsteğe bağlı tek seferlik tarih, yyyy-MM-dd"),
              "repeat": ["type": "string", "enum": ["none", "daily", "weekdays", "weekends", "custom"],
                         "description": "Tekrar. custom ise days kullan."] as [String: Any],
              "days": ["type": "array", "items": ["type": "integer"] as [String: Any],
                       "description": "custom tekrar günleri: 1=Pazar, 2=Pazartesi … 7=Cumartesi"] as [String: Any]],
             required: ["time"]),
        tool("set_timer",
             "Geri sayım zamanlayıcısı kurar (gerçek alarm olarak çalar). 'Ocaktaki yemek için 10 dakika kur' gibi.",
             ["seconds": num("Kaç saniye sonra çalsın"), "label": str("Kısa not")],
             required: ["seconds"]),
        tool("list_alarms", "Kurulmuş tüm alarm ve zamanlayıcıları listeler."),
        tool("cancel_alarms",
             "Alarmları iptal eder. id verilmezse hepsini siler.",
             ["id": str("list_alarms'dan gelen alarm kimliği (isteğe bağlı)")]),
        tool("find_contact",
             "Rehberde kişiyi ada göre arar, telefon numaralarını döndürür.",
             ["name": str("Kişinin adı")], required: ["name"]),
        tool("send_message",
             "SMS/iMessage veya WhatsApp mesajı hazırlar. iOS kuralı gereği kullanıcı son olarak 'Gönder'e basar.",
             ["recipient": str("Kişi adı (rehberden bulunur) ya da telefon numarası"),
              "text": str("Mesaj metni"),
              "app": ["type": "string", "enum": ["sms", "whatsapp"], "description": "Varsayılan sms"] as [String: Any]],
             required: ["recipient", "text"]),
        tool("make_call",
             "Telefon araması başlatır.",
             ["recipient": str("Kişi adı ya da numara"),
              "facetime": bool("FaceTime ile mi aransın")],
             required: ["recipient"]),
        tool("open_app",
             "Bir uygulamayı veya telefonun bir bölümünü açar: whatsapp, instagram, youtube, spotify, telegram, maps, google maps, settings, mail, music, photos, calendar, clock, notes, safari, appstore, twitter, facebook.",
             ["app": str("Uygulama adı"),
              "query": str("İsteğe bağlı arama/adres, örn. haritada aranacak yer veya YouTube araması")],
             required: ["app"]),
        tool("open_url", "Bir web adresini veya URL şemasını açar.",
             ["url": str("Tam URL")], required: ["url"]),
        tool("run_shortcut",
             "Kullanıcının Kestirmeler (Shortcuts) uygulamasındaki bir kestirmeyi çalıştırır. Wi-Fi, Bluetooth, Rahatsız Etme, ses seviyesi, gerçek Saat alarmı gibi iOS'un uygulamalara doğrudan izin vermediği şeyler için kullan.",
             ["name": str("Kestirmenin tam adı"), "input": str("Kestirmeye gönderilecek metin (isteğe bağlı)")],
             required: ["name"]),
        tool("flashlight", "El fenerini açar/kapatır.",
             ["on": bool("true açar, false kapatır"), "level": num("0.1-1 arası parlaklık (isteğe bağlı)")],
             required: ["on"]),
        tool("set_brightness", "Ekran parlaklığını ayarlar.",
             ["level": num("0 ile 1 arası")], required: ["level"]),
        tool("battery_status", "Pil yüzdesini ve şarj durumunu söyler."),
        tool("add_reminder", "Anımsatıcılar uygulamasına hatırlatma ekler.",
             ["title": str("Hatırlatma metni"), "due": str("İsteğe bağlı tarih-saat, yyyy-MM-dd HH:mm")],
             required: ["title"]),
        tool("add_calendar_event", "Takvime etkinlik ekler.",
             ["title": str("Etkinlik adı"),
              "start": str("Başlangıç, yyyy-MM-dd HH:mm"),
              "duration_minutes": num("Süre, dakika (varsayılan 60)")],
             required: ["title", "start"]),
        tool("look_camera",
             "Kameradan anlık fotoğraf çekip sana gösterir. Kullanıcı 'bak bakalım', 'bu ne', 'şunu oku', 'nasıl görünüyorum' derse kullan. front=true ön kamera.",
             ["front": bool("Ön (selfie) kamera mı")]),
        tool("set_language",
             "Konuşma tanıma dilini değiştirir. Kullanıcı başka bir dilde konuşmak istediğinde kullan.",
             ["language": str("Dil kodu veya adı, örn. en-US, de-DE, Almanca")],
             required: ["language"]),
        tool("remember",
             "Kullanıcı hakkında kalıcı bir bilgiyi hafızana kaydeder (adı, doğum günü, sevdiği şeyler, alerjileri, plakası, adresi...). Kullanıcı önemli bir şey söylediğinde kendiliğinden de kullan.",
             ["fact": str("Kısa, tek cümlelik bilgi")], required: ["fact"]),
        tool("forget", "Hafızadan bilgi siler.",
             ["query": str("Silinecek bilginin içinde geçen kelime")], required: ["query"]),
        tool("list_add",
             "Bir listeye öğe ekler: alışveriş, yapılacaklar, notlar, veresiye, film listesi vb.",
             ["list": str("Liste adı, örn. alışveriş"),
              "items": ["type": "array", "items": ["type": "string"] as [String: Any], "description": "Eklenecek öğeler"] as [String: Any]],
             required: ["list", "items"]),
        tool("list_remove", "Listeden öğe siler (alındı / yapıldı).",
             ["list": str("Liste adı"),
              "items": ["type": "array", "items": ["type": "string"] as [String: Any], "description": "Silinecek öğeler"] as [String: Any]],
             required: ["list", "items"]),
        tool("list_show", "Bir listeyi ya da list verilmezse tüm listeleri gösterir.",
             ["list": str("Liste adı (isteğe bağlı)")]),
        tool("list_clear", "Bir listeyi tamamen temizler.",
             ["list": str("Liste adı")], required: ["list"]),
        tool("get_location",
             "Kullanıcının şu anki konumunu ve adresini verir. Hava durumu, yakındaki eczane/benzinlik, 'neredeyim' gibi sorularda kullan.",
             [:]),
        tool("navigate",
             "Haritada yol tarifi başlatır.",
             ["destination": str("Gidilecek yer/adres"),
              "mode": ["type": "string", "enum": ["driving", "walking", "transit"], "description": "Ulaşım şekli"] as [String: Any],
              "app": ["type": "string", "enum": ["apple", "google", "waze"], "description": "Harita uygulaması (varsayılan apple)"] as [String: Any]],
             required: ["destination"]),
        tool("play_music",
             "Müzik çalar. Önce telefondaki müzik kitaplığında arar, yoksa Spotify / YouTube / Apple Music'te arama açar.",
             ["query": str("Şarkı, sanatçı ya da tür"),
              "app": ["type": "string", "enum": ["auto", "library", "spotify", "youtube", "applemusic"], "description": "Varsayılan auto"] as [String: Any]],
             required: ["query"]),
        tool("music_control", "Çalan müziği kontrol eder.",
             ["action": ["type": "string", "enum": ["play", "pause", "next", "previous"]] as [String: Any]],
             required: ["action"]),
        tool("clipboard",
             "Panoya metin kopyalar ya da panodaki metni okur.",
             ["action": ["type": "string", "enum": ["copy", "read"]] as [String: Any],
              "text": str("Kopyalanacak metin")],
             required: ["action"]),
        tool("share", "Metni paylaşım menüsüyle paylaşır (WhatsApp, Instagram, Mail, AirDrop...).",
             ["text": str("Paylaşılacak metin")], required: ["text"]),
        tool("device_status", "Pil, şarj, depolama alanı, iOS sürümü, model gibi cihaz bilgilerini verir."),
        tool("open_settings_page",
             "iOS Ayarlar uygulamasını açar (uygulamanın kendi sayfası). Wi-Fi/Bluetooth gibi sayfalar Apple tarafından engellendiği için onlar için run_shortcut öner.",
             [:]),
        tool("get_weather",
             "Hava durumunu verir (şu an + 4 günlük tahmin, yağış ihtimali, UV). place boşsa kullanıcının konumunu kullanır.",
             ["place": str("Şehir/ilçe adı (isteğe bağlı)")]),
        tool("exchange_rate",
             "Döviz kuru çevirir (USD, EUR, GBP, TRY, CHF, JPY…). Altın ve kripto için web_search kullan.",
             ["from": str("Kaynak para birimi kodu, örn. USD"),
              "to": str("Hedef para birimi kodu, örn. TRY"),
              "amount": num("Miktar (varsayılan 1)")],
             required: ["from", "to"]),
        tool("draw_image",
             "İstenen şeyin resmini çizer/üretir ve ekranda gösterir. 'Bana bir kedi resmi çiz', 'logo yap', 'davetiye tasarla' gibi.",
             ["prompt": str("Ayrıntılı resim tarifi (İngilizce daha iyi sonuç verir)"),
              "save_to_photos": bool("Fotoğraflar'a kaydedilsin mi")],
             required: ["prompt"]),
        tool("list_calendar_events", "Takvimdeki yaklaşan etkinlikleri okur.",
             ["days": num("Kaç gün ileriye bakılsın (varsayılan 1 = bugün)")]),
        tool("list_reminders", "Anımsatıcılar'daki tamamlanmamış hatırlatmaları okur."),
        // Anthropic sunucusunda çalışan araçlar: web araması ve web sayfası okuma
        ["type": "web_search_20260318", "name": "web_search", "max_uses": 5],
        ["type": "web_fetch_20260318", "name": "web_fetch", "max_uses": 3]
    ]

    /// Anahtarsız web araçları (yerel model ve Gemini için).
    static let keylessWebTools: [[String: Any]] = [
        tool("web_search", "İnternette arar (haber, fiyat, altın, maç, nöbetçi eczane, tarif, her şey).",
             ["query": str("Arama sorgusu")], required: ["query"]),
        tool("web_fetch", "Bir web sayfasını açıp metnini okur.",
             ["url": str("Tam adres (https://...)")], required: ["url"]),
        tool("wikipedia", "Wikipedia'da bir konuyu arar ve özetini verir (tarih, kişi, yer, bilim).",
             ["query": str("Konu"), "lang": str("Dil kodu, varsayılan tr")], required: ["query"])
    ]

    /// Gemini için fonksiyon tanımları (Claude'a özel sunucu araçları yerine yerel web araçları).
    static var geminiDeclarations: [[String: Any]] {
        var decls: [[String: Any]] = all.compactMap { t in
            guard t["type"] == nil, let name = t["name"] as? String else { return nil }
            var d: [String: Any] = ["name": name, "description": t["description"] as? String ?? ""]
            if let schema = t["input_schema"] as? [String: Any],
               let props = schema["properties"] as? [String: Any], !props.isEmpty {
                var params: [String: Any] = ["type": "object", "properties": props]
                if let req = schema["required"] as? [String], !req.isEmpty { params["required"] = req }
                d["parameters"] = params
            }
            return d
        }
        for t in keylessWebTools {
            guard let name = t["name"] as? String, let schema = t["input_schema"] as? [String: Any] else { continue }
            decls.append(["name": name, "description": t["description"] as? String ?? "", "parameters": schema])
        }
        return decls
    }

    static func label(for name: String) -> String {
        switch name {
        case "set_alarm": return "⏰ Alarm kuruluyor"
        case "set_timer": return "⏲️ Zamanlayıcı kuruluyor"
        case "list_alarms": return "📋 Alarmlara bakılıyor"
        case "cancel_alarms": return "🗑️ Alarm siliniyor"
        case "find_contact": return "👤 Rehbere bakılıyor"
        case "send_message": return "💬 Mesaj hazırlanıyor"
        case "make_call": return "📞 Aranıyor"
        case "open_app": return "📱 Uygulama açılıyor"
        case "open_url": return "🌐 Bağlantı açılıyor"
        case "run_shortcut": return "⚡ Kestirme çalıştırılıyor"
        case "flashlight": return "🔦 Fener"
        case "set_brightness": return "🔆 Parlaklık"
        case "battery_status", "device_status": return "🔋 Cihaz durumu"
        case "remember": return "🧠 Aklımda tutuyorum"
        case "forget": return "🧽 Unutuyorum"
        case "list_add": return "📝 Listeye ekleniyor"
        case "list_remove": return "✅ Listeden çıkarılıyor"
        case "list_show": return "📋 Liste"
        case "list_clear": return "🗑️ Liste temizleniyor"
        case "get_location": return "📍 Konum alınıyor"
        case "navigate": return "🧭 Yol tarifi"
        case "play_music", "music_control": return "🎵 Müzik"
        case "clipboard": return "📋 Pano"
        case "share": return "📤 Paylaşılıyor"
        case "open_settings_page": return "⚙️ Ayarlar"
        case "get_weather": return "🌤️ Hava durumuna bakılıyor"
        case "exchange_rate": return "💱 Kur hesaplanıyor"
        case "draw_image": return "🎨 Amca çiziyor"
        case "list_calendar_events": return "📅 Takvime bakılıyor"
        case "list_reminders": return "📝 Hatırlatmalara bakılıyor"
        case "web_search": return "🔎 İnternette aranıyor"
        case "web_fetch": return "🌐 Sayfa okunuyor"
        case "wikipedia": return "📚 Wikipedia'ya bakılıyor"
        case "add_reminder": return "📝 Hatırlatma ekleniyor"
        case "add_calendar_event": return "📅 Takvime ekleniyor"
        case "look_camera": return "📷 Amca bakıyor"
        case "set_language": return "🌍 Dil değişiyor"
        default: return "🔧 \(name)"
        }
    }
}

enum ToolOutput {
    case text(String)
    case error(String)
    case image(base64: String, note: String)
    /// Ekranda gösterilecek, modele sadece notu gidecek resim (draw_image)
    case picture(UIImage, note: String)

    func resultBlock(toolUseId: String) -> [String: Any] {
        switch self {
        case .text(let s):
            return ["type": "tool_result", "tool_use_id": toolUseId, "content": s]
        case .error(let s):
            return ["type": "tool_result", "tool_use_id": toolUseId, "content": s, "is_error": true]
        case .picture(_, let note):
            return ["type": "tool_result", "tool_use_id": toolUseId, "content": note]
        case .image(let b64, let note):
            return [
                "type": "tool_result",
                "tool_use_id": toolUseId,
                "content": [
                    ["type": "image",
                     "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]] as [String: Any],
                    ["type": "text", "text": note]
                ]
            ]
        }
    }
}

extension ToolOutput {
    /// Gemini functionResponse parçaları (+ görsel varsa ayrı inlineData parçası).
    func geminiParts(name: String, id: String?) -> [[String: Any]] {
        var response: [String: Any]
        var extra: [[String: Any]] = []
        switch self {
        case .text(let s): response = ["result": s]
        case .error(let s): response = ["error": s]
        case .picture(_, let note): response = ["result": note]
        case .image(let b64, let note):
            response = ["result": note + " (görüntü bu mesaja ekli)"]
            extra = [["inlineData": ["mimeType": "image/jpeg", "data": b64]]]
        }
        var fr: [String: Any] = ["name": name, "response": response]
        if let id { fr["id"] = id }
        return [["functionResponse": fr]] + extra
    }
}
