import Foundation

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
             "Belirli bir saate alarm kurar (sesli bildirim). Kullanıcı 'yarın 7'de uyandır', 'her gün 8:30 alarm kur' derse kullan.",
             ["time": str("24 saat formatında saat, örn. 07:30"),
              "label": str("Alarm çaldığında görünecek kısa not"),
              "date": str("İsteğe bağlı tarih, yyyy-MM-dd. Boşsa saat geçmediyse bugün, geçtiyse yarın."),
              "repeat_daily": bool("Her gün tekrarlansın mı")],
             required: ["time"]),
        tool("set_timer",
             "Geri sayım zamanlayıcısı kurar. 'Ocaktaki yemek için 10 dakika kur' gibi.",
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
        // Anthropic sunucusunda çalışan web araması (hava durumu, haberler, fiyatlar vb.)
        ["type": "web_search_20260318", "name": "web_search", "max_uses": 3]
    ]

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
        case "battery_status": return "🔋 Pil kontrolü"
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

    func resultBlock(toolUseId: String) -> [String: Any] {
        switch self {
        case .text(let s):
            return ["type": "tool_result", "tool_use_id": toolUseId, "content": s]
        case .error(let s):
            return ["type": "tool_result", "tool_use_id": toolUseId, "content": s, "is_error": true]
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
