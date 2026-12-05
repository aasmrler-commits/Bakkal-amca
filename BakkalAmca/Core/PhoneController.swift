import Foundation
import UIKit
import AVFoundation
import Contacts
import EventKit
import MessageUI
import UserNotifications
import MediaPlayer
import CoreLocation

struct MessageDraft: Identifiable {
    let id = UUID()
    let recipients: [String]
    let body: String
}

/// Claude'un çağırdığı araçları telefonda gerçekten çalıştırır.
@MainActor
final class PhoneController {
    var onComposeMessage: (@MainActor (MessageDraft) -> Void)?
    var onLanguageChange: (@MainActor (AmcaLanguage) -> Void)?
    var onCaptureCamera: (@MainActor (Bool) async -> UIImage?)?
    var onShare: (@MainActor (String) -> Void)?

    private let location = LocationService()

    private let eventStore = EKEventStore()
    private let contactStore = CNContactStore()

    func execute(name: String, input: [String: Any]) async -> ToolOutput {
        do {
            switch name {
            case "set_alarm": return try await setAlarm(input)
            case "set_timer": return try await setTimer(input)
            case "list_alarms": return await listAlarms()
            case "cancel_alarms": return await cancelAlarms(input)
            case "find_contact": return try await findContact(input)
            case "send_message": return try await sendMessage(input)
            case "make_call": return try await makeCall(input)
            case "open_app": return await openApp(input)
            case "open_url": return await openURLTool(input)
            case "run_shortcut": return await runShortcut(input)
            case "flashlight": return try flashlight(input)
            case "set_brightness": return setBrightness(input)
            case "battery_status", "device_status": return deviceStatus()
            case "remember": return remember(input)
            case "forget": return forget(input)
            case "list_add": return listAdd(input)
            case "list_remove": return listRemove(input)
            case "list_show": return listShow(input)
            case "list_clear": return listClear(input)
            case "get_location": return await getLocation()
            case "navigate": return await navigate(input)
            case "play_music": return await playMusic(input)
            case "music_control": return musicControl(input)
            case "clipboard": return clipboard(input)
            case "share": return share(input)
            case "open_settings_page": return await openSettingsPage()
            case "list_calendar_events": return try await listEvents(input)
            case "list_reminders": return try await listReminders()
            case "add_reminder": return try await addReminder(input)
            case "add_calendar_event": return try await addEvent(input)
            case "look_camera": return await lookCamera(input)
            case "set_language": return setLanguage(input)
            default: return .error("Bilinmeyen araç: \(name)")
            }
        } catch {
            return .error("Hata: \(error.localizedDescription)")
        }
    }

    // MARK: - Yardımcılar

    private func string(_ input: [String: Any], _ key: String) -> String? {
        guard let s = input[key] as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private func number(_ input: [String: Any], _ key: String) -> Double? {
        if let n = input[key] as? NSNumber { return n.doubleValue }
        if let s = input[key] as? String { return Double(s) }
        return nil
    }

    private func bool(_ input: [String: Any], _ key: String) -> Bool {
        if let b = input[key] as? Bool { return b }
        if let n = input[key] as? NSNumber { return n.boolValue }
        if let s = input[key] as? String { return s.lowercased() == "true" }
        return false
    }

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM EEEE HH:mm"
        return f
    }()

    @discardableResult
    private func open(_ url: URL) async -> Bool {
        await UIApplication.shared.open(url, options: [:])
    }

    // MARK: - Alarm & zamanlayıcı

    private func setAlarm(_ input: [String: Any]) async throws -> ToolOutput {
        guard let time = string(input, "time") else { return .error("Saat eksik") }
        let parts = time.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count >= 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else {
            return .error("Saat formatı HH:mm olmalı")
        }
        let label = string(input, "label") ?? "Hadi kalk bakalım evlat! ☀️"
        var date: Date?
        if let d = string(input, "date"),
           let parsed = Self.dateTimeFormatter.date(from: "\(d) \(String(format: "%02d:%02d", parts[0], parts[1]))") {
            date = parsed
        }
        var weekdays: [Int] = []
        switch string(input, "repeat") ?? "none" {
        case "daily": weekdays = Array(1...7)
        case "weekdays": weekdays = [2, 3, 4, 5, 6]
        case "weekends": weekdays = [1, 7]
        case "custom":
            weekdays = (input["days"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }.filter { (1...7).contains($0) }
        default: break
        }
        if input["repeat_daily"] as? Bool == true { weekdays = Array(1...7) }
        if !weekdays.isEmpty { date = nil }

        let service = AlarmService.shared
        let id = try await service.schedule(hour: parts[0], minute: parts[1], date: date, weekdays: weekdays, label: label)
        let when = String(format: "%02d:%02d", parts[0], parts[1])
        let kind = service.usesAlarmKit ? "Gerçek alarm" : "Bildirim alarmı (iOS 26 altı: sessiz modda çalmayabilir)"
        var result = "\(kind) kuruldu: \(when)"
        if let date { result += ", \(Self.displayFormatter.string(from: date))" }
        if !weekdays.isEmpty { result += weekdays.count == 7 ? ", her gün" : ", \(weekdays.count) gün/hafta" }
        result += " (id: \(id))."

        if !service.usesAlarmKit && UserDefaults.standard.bool(forKey: "useAlarmShortcut") {
            var c = URLComponents(string: "shortcuts://run-shortcut")!
            c.queryItems = [.init(name: "name", value: "Amca Alarm"),
                            .init(name: "input", value: "text"),
                            .init(name: "text", value: when)]
            if let url = c.url, await open(url) {
                result += " Ayrıca 'Amca Alarm' kestirmesiyle Saat uygulamasına da kuruldu."
            }
        }
        return .text(result)
    }

    private func setTimer(_ input: [String: Any]) async throws -> ToolOutput {
        guard let secs = number(input, "seconds"), secs >= 1 else { return .error("Süre eksik") }
        let id = try await AlarmService.shared.timer(seconds: secs, label: string(input, "label") ?? "Vakit tamam evlat!")
        let m = Int(secs) / 60, sec = Int(secs) % 60
        return .text("Zamanlayıcı kuruldu: \(m > 0 ? "\(m) dk " : "")\(sec > 0 ? "\(sec) sn" : "") (id: \(id)).")
    }

    private func listAlarms() async -> ToolOutput {
        let lines = await AlarmService.shared.list()
        return .text(lines.isEmpty ? "Kurulu alarm yok." : lines.joined(separator: "\n"))
    }

    private func cancelAlarms(_ input: [String: Any]) async -> ToolOutput {
        .text(await AlarmService.shared.cancel(id: string(input, "id")))
    }

    // MARK: - Kişiler, mesaj, arama

    private func contacts(matching name: String) async throws -> [(String, [String])] {
        let granted = try await contactStore.requestAccess(for: .contacts)
        guard granted else { throw ClaudeError(message: "Rehber izni yok.") }
        let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor]
        let found = try contactStore.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: name), keysToFetch: keys)
        return found.map { c in
            let full = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            return (full.isEmpty ? c.nickname : full, c.phoneNumbers.map { $0.value.stringValue })
        }
    }

    private func findContact(_ input: [String: Any]) async throws -> ToolOutput {
        guard let name = string(input, "name") else { return .error("İsim eksik") }
        let list = try await contacts(matching: name)
        if list.isEmpty { return .text("Rehberde '\(name)' bulunamadı.") }
        return .text(list.map { "\($0.0): \($0.1.joined(separator: ", "))" }.joined(separator: "\n"))
    }

    /// Numara ise olduğu gibi, isim ise rehberden ilk numarayı döndürür.
    private func resolveNumber(_ recipient: String) async throws -> (number: String, display: String) {
        let digits = recipient.filter { $0.isNumber || $0 == "+" }
        if digits.filter(\.isNumber).count >= 7 { return (digits, recipient) }
        let list = try await contacts(matching: recipient)
        guard let first = list.first(where: { !$0.1.isEmpty }), let num = first.1.first else {
            throw ClaudeError(message: "Rehberde '\(recipient)' için numara bulunamadı. find_contact ile farklı isim dene veya kullanıcıdan numara iste.")
        }
        return (num, first.0)
    }

    private func sendMessage(_ input: [String: Any]) async throws -> ToolOutput {
        guard let recipient = string(input, "recipient"), let text = string(input, "text") else {
            return .error("Alıcı ve metin gerekli")
        }
        let (number, display) = try await resolveNumber(recipient)
        let app = string(input, "app") ?? "sms"

        if app == "whatsapp" {
            var digits = number.filter(\.isNumber)
            if digits.hasPrefix("0") { digits = "90" + digits.dropFirst() } // yerel TR numarası
            var c = URLComponents(string: "https://wa.me/\(digits)")!
            c.queryItems = [.init(name: "text", value: text)]
            guard let url = c.url else { return .error("WhatsApp bağlantısı oluşturulamadı") }
            let ok = await open(url)
            return ok ? .text("WhatsApp'ta \(display) için mesaj hazırlandı; kullanıcı Gönder'e basmalı.")
                      : .error("WhatsApp açılamadı.")
        }

        if MFMessageComposeViewController.canSendText() {
            onComposeMessage?(MessageDraft(recipients: [number], body: text))
            return .text("\(display) (\(number)) için mesaj ekranı açıldı; kullanıcı Gönder'e basınca gidecek.")
        }
        let body = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "sms:\(number)&body=\(body)"), await open(url) {
            return .text("Mesajlar uygulaması açıldı; kullanıcı Gönder'e basmalı.")
        }
        return .error("Bu cihaz mesaj gönderemiyor.")
    }

    private func makeCall(_ input: [String: Any]) async throws -> ToolOutput {
        guard let recipient = string(input, "recipient") else { return .error("Kimi arayayım?") }
        let (number, display) = try await resolveNumber(recipient)
        let clean = number.filter { $0.isNumber || $0 == "+" }
        let scheme = bool(input, "facetime") ? "facetime" : "tel"
        guard let url = URL(string: "\(scheme)://\(clean)") else { return .error("Numara hatalı") }
        let ok = await open(url)
        return ok ? .text("\(display) aranıyor (\(clean)).") : .error("Arama başlatılamadı (simülatör veya iPad olabilir).")
    }

    // MARK: - Uygulamalar & kestirmeler

    private func openApp(_ input: [String: Any]) async -> ToolOutput {
        guard let raw = string(input, "app") else { return .error("Uygulama adı eksik") }
        let app = raw.lowercased()
        let q = (string(input, "query") ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""

        let candidates: [String]
        switch app {
        case "whatsapp": candidates = ["whatsapp://"]
        case "instagram": candidates = ["instagram://app"]
        case "youtube": candidates = q.isEmpty ? ["youtube://"] : ["youtube://results?search_query=\(q)", "https://www.youtube.com/results?search_query=\(q)"]
        case "spotify": candidates = q.isEmpty ? ["spotify://"] : ["spotify:search:\(q)"]
        case "telegram": candidates = ["tg://"]
        case "twitter", "x": candidates = ["twitter://", "https://x.com"]
        case "facebook": candidates = ["fb://", "https://facebook.com"]
        case "maps", "harita", "haritalar", "apple maps": candidates = ["maps://?q=\(q)"]
        case "google maps": candidates = ["comgooglemaps://?q=\(q)", "https://maps.google.com/?q=\(q)"]
        case "settings", "ayarlar": candidates = [UIApplication.openSettingsURLString]
        case "mail", "eposta", "e-posta": candidates = ["message://", "mailto:"]
        case "music", "müzik": candidates = ["music://"]
        case "photos", "fotoğraflar": candidates = ["photos-redirect://"]
        case "calendar", "takvim": candidates = ["calshow://"]
        case "clock", "saat": candidates = ["clock-alarm://", "shortcuts://"]
        case "notes", "notlar": candidates = ["mobilenotes://"]
        case "safari": candidates = [q.isEmpty ? "https://www.google.com" : "https://www.google.com/search?q=\(q)"]
        case "appstore", "app store": candidates = ["itms-apps://"]
        case "shortcuts", "kestirmeler": candidates = ["shortcuts://"]
        default:
            candidates = ["\(app.replacingOccurrences(of: " ", with: ""))://"]
        }
        for c in candidates {
            if let url = URL(string: c), await open(url) { return .text("\(raw) açıldı.") }
        }
        return .error("\(raw) açılamadı. Yüklü olmayabilir ya da iOS bu uygulamayı dışarıdan açmaya izin vermiyor.")
    }

    private func openURLTool(_ input: [String: Any]) async -> ToolOutput {
        guard let s = string(input, "url"), let url = URL(string: s) else { return .error("URL hatalı") }
        return await open(url) ? .text("\(s) açıldı.") : .error("\(s) açılamadı.")
    }

    private func runShortcut(_ input: [String: Any]) async -> ToolOutput {
        guard let name = string(input, "name") else { return .error("Kestirme adı eksik") }
        var c = URLComponents(string: "shortcuts://run-shortcut")!
        var items: [URLQueryItem] = [.init(name: "name", value: name)]
        if let text = string(input, "input") {
            items += [.init(name: "input", value: "text"), .init(name: "text", value: text)]
        }
        c.queryItems = items
        guard let url = c.url else { return .error("Kestirme bağlantısı oluşturulamadı") }
        return await open(url)
            ? .text("'\(name)' kestirmesi çalıştırıldı. (Kestirme yoksa Kestirmeler uygulaması hata gösterir.)")
            : .error("Kestirmeler uygulaması açılamadı.")
    }

    // MARK: - Donanım

    private func flashlight(_ input: [String: Any]) throws -> ToolOutput {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else {
            return .error("Bu cihazda fener yok.")
        }
        let on = bool(input, "on")
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if on {
            let level = Float(min(1, max(0.1, number(input, "level") ?? 1)))
            try device.setTorchModeOn(level: level)
        } else {
            device.torchMode = .off
        }
        return .text(on ? "Fener açıldı." : "Fener kapatıldı.")
    }

    private func setBrightness(_ input: [String: Any]) -> ToolOutput {
        guard var level = number(input, "level") else { return .error("Seviye eksik") }
        if level > 1 { level /= 100 } // 70 gibi yüzde gelirse
        level = min(1, max(0, level))
        let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen
        screen?.brightness = CGFloat(level)
        return .text("Parlaklık %\(Int(level * 100)) yapıldı.")
    }

    // MARK: - Hafıza & listeler

    private func strings(_ input: [String: Any], _ key: String) -> [String] {
        if let arr = input[key] as? [Any] { return arr.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        if let s = string(input, key) { return s.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        return []
    }

    private func remember(_ input: [String: Any]) -> ToolOutput {
        guard let fact = string(input, "fact") else { return .error("Bilgi eksik") }
        MemoryStore.shared.remember(fact)
        return .text("Hafızaya yazıldı: \(fact)")
    }

    private func forget(_ input: [String: Any]) -> ToolOutput {
        guard let q = string(input, "query") else { return .error("Ne unutulacak?") }
        let n = MemoryStore.shared.forget(q)
        return .text(n > 0 ? "\(n) bilgi silindi." : "Böyle bir bilgi yoktu.")
    }

    private func listAdd(_ input: [String: Any]) -> ToolOutput {
        guard let list = string(input, "list") else { return .error("Liste adı eksik") }
        let l = MemoryStore.shared.add(strings(input, "items"), to: list)
        return .text("\(list) listesi (\(l.count)): " + l.joined(separator: ", "))
    }

    private func listRemove(_ input: [String: Any]) -> ToolOutput {
        guard let list = string(input, "list") else { return .error("Liste adı eksik") }
        let l = MemoryStore.shared.remove(strings(input, "items"), from: list)
        return .text(l.isEmpty ? "\(list) listesi boşaldı." : "\(list) listesinde kalanlar: " + l.joined(separator: ", "))
    }

    private func listShow(_ input: [String: Any]) -> ToolOutput {
        let all = MemoryStore.shared.lists
        if let list = string(input, "list") {
            let l = all[MemoryStore.listKey(list)] ?? []
            return .text(l.isEmpty ? "\(list) listesi boş." : "\(list): " + l.joined(separator: ", "))
        }
        if all.isEmpty { return .text("Hiç liste yok.") }
        return .text(all.keys.sorted().map { "\($0): \(all[$0]!.joined(separator: ", "))" }.joined(separator: "\n"))
    }

    private func listClear(_ input: [String: Any]) -> ToolOutput {
        guard let list = string(input, "list") else { return .error("Liste adı eksik") }
        MemoryStore.shared.clear(list: list)
        return .text("\(list) listesi temizlendi.")
    }

    // MARK: - Konum & harita

    private func getLocation() async -> ToolOutput {
        guard let loc = await location.current() else {
            return .error("Konum alınamadı. Konum izni kapalı olabilir (Ayarlar > Amca > Konum).")
        }
        let address = await LocationService.address(for: loc) ?? "adres bulunamadı"
        return .text(String(format: "Enlem %.5f, boylam %.5f (±%.0f m). Adres: %@",
                            loc.coordinate.latitude, loc.coordinate.longitude, loc.horizontalAccuracy, address))
    }

    private func navigate(_ input: [String: Any]) async -> ToolOutput {
        guard let dest = string(input, "destination") else { return .error("Nereye?") }
        let q = dest.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? dest
        let mode = string(input, "mode") ?? "driving"
        let candidates: [String]
        switch string(input, "app") ?? "apple" {
        case "google":
            let gm = mode == "walking" ? "walking" : (mode == "transit" ? "transit" : "driving")
            candidates = ["comgooglemaps://?daddr=\(q)&directionsmode=\(gm)",
                          "https://www.google.com/maps/dir/?api=1&destination=\(q)&travelmode=\(gm)"]
        case "waze":
            candidates = ["waze://?q=\(q)&navigate=yes", "https://waze.com/ul?q=\(q)&navigate=yes"]
        default:
            let flag = mode == "walking" ? "w" : (mode == "transit" ? "r" : "d")
            candidates = ["maps://?daddr=\(q)&dirflg=\(flag)"]
        }
        for c in candidates {
            if let url = URL(string: c), await open(url) { return .text("\(dest) için yol tarifi açıldı.") }
        }
        return .error("Harita açılamadı.")
    }

    // MARK: - Müzik

    private func playMusic(_ input: [String: Any]) async -> ToolOutput {
        guard let query = string(input, "query") else { return .error("Ne çalayım?") }
        let app = string(input, "app") ?? "auto"
        if app == "auto" || app == "library" {
            let status = await withCheckedContinuation { (c: CheckedContinuation<MPMediaLibraryAuthorizationStatus, Never>) in
                MPMediaLibrary.requestAuthorization { c.resume(returning: $0) }
            }
            if status == .authorized {
                var items: [MPMediaItem] = []
                for prop in [MPMediaItemPropertyTitle, MPMediaItemPropertyArtist, MPMediaItemPropertyAlbumTitle] {
                    let mq = MPMediaQuery.songs()
                    mq.addFilterPredicate(MPMediaPropertyPredicate(value: query, forProperty: prop, comparisonType: .contains))
                    items = mq.items ?? []
                    if !items.isEmpty { break }
                }
                if !items.isEmpty {
                    let player = MPMusicPlayerController.systemMusicPlayer
                    player.setQueue(with: MPMediaItemCollection(items: items))
                    player.play()
                    return .text("Kitaplıktan çalıyor: \(items.first?.title ?? query) (\(items.count) şarkı).")
                }
            }
            if app == "library" { return .text("Kitaplıkta '\(query)' bulunamadı.") }
        }
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let candidates: [String]
        switch app {
        case "youtube": candidates = ["youtube://results?search_query=\(q)", "https://www.youtube.com/results?search_query=\(q)"]
        case "applemusic": candidates = ["music://music.apple.com/search?term=\(q)", "https://music.apple.com/search?term=\(q)"]
        default: candidates = ["spotify:search:\(q)", "youtube://results?search_query=\(q)", "https://www.youtube.com/results?search_query=\(q)"]
        }
        for c in candidates {
            if let url = URL(string: c), await open(url) { return .text("'\(query)' için arama açıldı; kullanıcı çalmak istediğine dokunacak.") }
        }
        return .error("Müzik uygulaması açılamadı.")
    }

    private func musicControl(_ input: [String: Any]) -> ToolOutput {
        let player = MPMusicPlayerController.systemMusicPlayer
        switch string(input, "action") ?? "" {
        case "play": player.play()
        case "pause": player.pause()
        case "next": player.skipToNextItem()
        case "previous": player.skipToPreviousItem()
        default: return .error("Bilinmeyen komut")
        }
        return .text("Tamam. (Sadece Apple Müzik çaları kontrol edilebilir.)")
    }

    // MARK: - Pano, paylaşım, cihaz

    private func clipboard(_ input: [String: Any]) -> ToolOutput {
        if string(input, "action") == "copy" {
            guard let t = string(input, "text") else { return .error("Metin eksik") }
            UIPasteboard.general.string = t
            return .text("Panoya kopyalandı.")
        }
        guard let t = UIPasteboard.general.string, !t.isEmpty else { return .text("Pano boş.") }
        return .text("Panodaki metin: \(t.prefix(4000))")
    }

    private func share(_ input: [String: Any]) -> ToolOutput {
        guard let t = string(input, "text") else { return .error("Metin eksik") }
        onShare?(t)
        return .text("Paylaşım menüsü açıldı.")
    }

    private func openSettingsPage() async -> ToolOutput {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return .error("Açılamadı") }
        return await open(url) ? .text("Ayarlar açıldı.") : .error("Ayarlar açılamadı.")
    }

    private func deviceStatus() -> ToolOutput {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        let state: String
        switch device.batteryState {
        case .charging: state = "şarj oluyor"
        case .full: state = "dolu"
        case .unplugged: state = "şarjda değil"
        default: state = "bilinmiyor"
        }
        var parts: [String] = []
        if level >= 0 { parts.append("Pil %\(Int(level * 100)), \(state)") }
        parts.append("Düşük güç modu \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "açık" : "kapalı")")
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let free = attrs[.systemFreeSize] as? NSNumber, let total = attrs[.systemSize] as? NSNumber {
            parts.append(String(format: "Boş alan %.1f GB / %.0f GB", free.doubleValue / 1e9, total.doubleValue / 1e9))
        }
        parts.append("\(device.model), \(device.systemName) \(device.systemVersion)")
        parts.append("Isı durumu: \(["normal", "ılık", "sıcak", "çok sıcak"][min(3, ProcessInfo.processInfo.thermalState.rawValue)])")
        return .text(parts.joined(separator: ". ") + ".")
    }

    // MARK: - Takvim & anımsatıcı

    private func addReminder(_ input: [String: Any]) async throws -> ToolOutput {
        guard let title = string(input, "title") else { return .error("Başlık eksik") }
        guard try await eventStore.requestFullAccessToReminders() else { return .error("Anımsatıcı izni yok.") }
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = title
        reminder.calendar = eventStore.defaultCalendarForNewReminders()
        var extra = ""
        if let dueStr = string(input, "due"), let due = Self.dateTimeFormatter.date(from: dueStr) {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            reminder.addAlarm(EKAlarm(absoluteDate: due))
            extra = " (\(Self.displayFormatter.string(from: due)))"
        }
        try eventStore.save(reminder, commit: true)
        return .text("Hatırlatma eklendi: \(title)\(extra)")
    }

    private func addEvent(_ input: [String: Any]) async throws -> ToolOutput {
        guard let title = string(input, "title"),
              let startStr = string(input, "start"),
              let start = Self.dateTimeFormatter.date(from: startStr) else {
            return .error("Başlık ve başlangıç (yyyy-MM-dd HH:mm) gerekli")
        }
        guard try await eventStore.requestFullAccessToEvents() else { return .error("Takvim izni yok.") }
        let event = EKEvent(eventStore: eventStore)
        event.title = title
        event.startDate = start
        event.endDate = start.addingTimeInterval((number(input, "duration_minutes") ?? 60) * 60)
        event.calendar = eventStore.defaultCalendarForNewEvents
        event.addAlarm(EKAlarm(relativeOffset: -15 * 60))
        try eventStore.save(event, span: .thisEvent)
        return .text("Takvime eklendi: \(title), \(Self.displayFormatter.string(from: start))")
    }

    private func listEvents(_ input: [String: Any]) async throws -> ToolOutput {
        guard try await eventStore.requestFullAccessToEvents() else { return .error("Takvim izni yok.") }
        let days = max(1, Int(number(input, "days") ?? 1))
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
        let events = eventStore.events(matching: eventStore.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
        if events.isEmpty { return .text(days == 1 ? "Bugün takvimde etkinlik yok." : "Önümüzdeki \(days) günde etkinlik yok.") }
        let lines = events.prefix(40).map { e -> String in
            let when = e.isAllDay ? "tüm gün" : Self.displayFormatter.string(from: e.startDate)
            let place = (e.location?.isEmpty == false) ? " @ \(e.location!)" : ""
            return "- \(when): \(e.title ?? "(başlıksız)")\(place)"
        }
        return .text(lines.joined(separator: "\n"))
    }

    private func listReminders() async throws -> ToolOutput {
        guard try await eventStore.requestFullAccessToReminders() else { return .error("Anımsatıcı izni yok.") }
        let predicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let store = eventStore
        let titles: [String] = await withCheckedContinuation { c in
            store.fetchReminders(matching: predicate) { reminders in
                let list = (reminders ?? []).prefix(50).map { r -> String in
                    var t = "- \(r.title ?? "")"
                    if let d = r.dueDateComponents?.date { t += " (\(DateFormatter.localizedString(from: d, dateStyle: .short, timeStyle: .short)))" }
                    return t
                }
                c.resume(returning: Array(list))
            }
        }
        return .text(titles.isEmpty ? "Bekleyen hatırlatma yok." : titles.joined(separator: "\n"))
    }

    /// Hava durumu için konum (izin yoksa nil).
    func currentLocation() async -> CLLocation? { await location.current() }

    // MARK: - Kamera & dil

    private func lookCamera(_ input: [String: Any]) async -> ToolOutput {
        guard let capture = onCaptureCamera else { return .error("Kamera hazır değil") }
        guard let image = await capture(bool(input, "front")) else {
            return .error("Kameradan görüntü alınamadı (izin verilmemiş olabilir).")
        }
        guard let b64 = image.amcaJPEGBase64() else { return .error("Görüntü işlenemedi") }
        return .image(base64: b64, note: "Kameradan şu an çekilen görüntü.")
    }

    private func setLanguage(_ input: [String: Any]) -> ToolOutput {
        guard let raw = string(input, "language"), let lang = Languages.find(raw) else {
            return .error("Bu dil desteklenmiyor. Desteklenenler: " + Languages.all.map(\.code).joined(separator: ", "))
        }
        onLanguageChange?(lang)
        return .text("Konuşma dili \(lang.name) (\(lang.code)) yapıldı.")
    }
}
