import Foundation
import UIKit
import AVFoundation
import Contacts
import EventKit
import MessageUI
import UserNotifications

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
            case "battery_status": return battery()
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

    private func ensureNotificationPermission() async throws {
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        if !granted { throw ClaudeError(message: "Bildirim izni yok. Ayarlar > Amca > Bildirimler'den açılmalı.") }
    }

    private func setAlarm(_ input: [String: Any]) async throws -> ToolOutput {
        guard let time = string(input, "time") else { return .error("Saat eksik") }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else {
            return .error("Saat formatı HH:mm olmalı")
        }
        try await ensureNotificationPermission()
        let repeatDaily = bool(input, "repeat_daily")
        let label = string(input, "label") ?? "Hadi kalk bakalım evlat! ☀️"

        var comps = DateComponents()
        comps.hour = parts[0]
        comps.minute = parts[1]
        var fireDate: Date?
        if !repeatDaily {
            let cal = Calendar.current
            var target: Date
            if let dateStr = string(input, "date"),
               let d = Self.dateTimeFormatter.date(from: "\(dateStr) \(String(format: "%02d:%02d", parts[0], parts[1]))") {
                target = d
            } else {
                target = cal.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) ?? Date()
                if target <= Date() { target = cal.date(byAdding: .day, value: 1, to: target) ?? target }
            }
            fireDate = target
            comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: target)
        }

        let content = UNMutableNotificationContent()
        content.title = "⏰ Bakkal Amca"
        content.body = label
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let id = "amca-alarm-\(UUID().uuidString.prefix(8))"
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: repeatDaily)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))

        var result = repeatDaily
            ? "Her gün \(time) için alarm kuruldu (id: \(id))."
            : "Alarm kuruldu: \(Self.displayFormatter.string(from: fireDate ?? Date())) (id: \(id))."

        // İsteğe bağlı: kullanıcı "Amca Alarm" kestirmesini kurduysa gerçek Saat alarmı da oluştur
        if UserDefaults.standard.bool(forKey: "useAlarmShortcut") {
            var c = URLComponents(string: "shortcuts://run-shortcut")!
            c.queryItems = [.init(name: "name", value: "Amca Alarm"),
                            .init(name: "input", value: "text"),
                            .init(name: "text", value: String(format: "%02d:%02d", parts[0], parts[1]))]
            if let url = c.url, await open(url) {
                result += " Ayrıca Saat uygulamasına da 'Amca Alarm' kestirmesiyle gönderildi."
            }
        } else {
            result += " Not: Bu bir bildirim alarmıdır; telefon sessizdeyse ses çıkmayabilir."
        }
        return .text(result)
    }

    private func setTimer(_ input: [String: Any]) async throws -> ToolOutput {
        guard let secs = number(input, "seconds"), secs >= 1 else { return .error("Süre eksik") }
        try await ensureNotificationPermission()
        let content = UNMutableNotificationContent()
        content.title = "⏲️ Süre doldu!"
        content.body = string(input, "label") ?? "Bakkal Amca: Vakit tamam evlat."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let id = "amca-timer-\(UUID().uuidString.prefix(8))"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: secs, repeats: false)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        return .text("Zamanlayıcı kuruldu: \(Int(secs)) saniye (id: \(id)).")
    }

    private func listAlarms() async -> ToolOutput {
        let reqs = await UNUserNotificationCenter.current().pendingNotificationRequests()
        if reqs.isEmpty { return .text("Kurulu alarm yok.") }
        let lines = reqs.map { r -> String in
            var when = "?"
            if let t = r.trigger as? UNCalendarNotificationTrigger, let d = t.nextTriggerDate() {
                when = Self.displayFormatter.string(from: d) + (t.repeats ? " (her gün)" : "")
            } else if let t = r.trigger as? UNTimeIntervalNotificationTrigger, let d = t.nextTriggerDate() {
                when = Self.displayFormatter.string(from: d)
            }
            return "- \(r.identifier): \(when) – \(r.content.body)"
        }
        return .text(lines.joined(separator: "\n"))
    }

    private func cancelAlarms(_ input: [String: Any]) async -> ToolOutput {
        let center = UNUserNotificationCenter.current()
        if let id = string(input, "id") {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            return .text("\(id) iptal edildi.")
        }
        center.removeAllPendingNotificationRequests()
        return .text("Tüm alarmlar iptal edildi.")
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

    private func battery() -> ToolOutput {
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
        if level < 0 { return .text("Pil bilgisi alınamadı.") }
        return .text("Pil %\(Int(level * 100)), \(state). Düşük güç modu: \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "açık" : "kapalı").")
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
