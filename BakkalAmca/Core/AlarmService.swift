import Foundation
import SwiftUI
import UserNotifications
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Alarm ve zamanlayıcılar.
/// iOS 26+ : AlarmKit ile GERÇEK alarm (sessiz modda da çalar, kilit ekranında tam ekran).
/// Daha eski iOS: zaman-hassas bildirim.
@MainActor
final class AlarmService {
    static let shared = AlarmService()

    private let labelsKey = "alarmLabels"
    private var labels: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: labelsKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: labelsKey) }
    }

    var usesAlarmKit: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    // MARK: - Kur

    /// - weekdays: 1=Pazar … 7=Cumartesi (Calendar sırası). Boşsa tek seferlik.
    func schedule(hour: Int, minute: Int, date: Date?, weekdays: [Int], label: String) async throws -> String {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            return try await scheduleAlarmKit(hour: hour, minute: minute, date: date, weekdays: weekdays, label: label)
        }
        #endif
        return try await scheduleNotification(hour: hour, minute: minute, date: date, weekdays: weekdays, label: label)
    }

    func timer(seconds: TimeInterval, label: String) async throws -> String {
        let fire = Date().addingTimeInterval(seconds)
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            return try await scheduleAlarmKitFixed(fire, label: label)
        }
        #endif
        try await ensureNotificationPermission()
        let content = notificationContent(title: "⏲️ Süre doldu!", body: label)
        let id = "amca-timer-\(UUID().uuidString.prefix(8))"
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: id, content: content,
                                  trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)))
        labels[id] = label
        return id
    }

    // MARK: - Listele / sil

    func list() async -> [String] {
        var lines: [String] = []
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMM EEE HH:mm"

        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            if let alarms = try? AlarmManager.shared.alarms {
                for a in alarms {
                    let id = a.id.uuidString
                    lines.append("- \(id): \(describe(a.schedule, formatter: f)) – \(labels[id] ?? "Alarm") [\(a.state)]")
                }
            }
        }
        #endif

        let reqs = await UNUserNotificationCenter.current().pendingNotificationRequests()
        for r in reqs {
            var when = "?"
            if let t = r.trigger as? UNCalendarNotificationTrigger, let d = t.nextTriggerDate() {
                when = f.string(from: d) + (t.repeats ? " (tekrarlı)" : "")
            } else if let t = r.trigger as? UNTimeIntervalNotificationTrigger, let d = t.nextTriggerDate() {
                when = f.string(from: d)
            }
            lines.append("- \(r.identifier): \(when) – \(r.content.body)")
        }
        return lines
    }

    func cancel(id: String?) async -> String {
        let center = UNUserNotificationCenter.current()
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            if let id, let uuid = UUID(uuidString: id) {
                try? AlarmManager.shared.cancel(id: uuid)
            } else if id == nil, let alarms = try? AlarmManager.shared.alarms {
                for a in alarms { try? AlarmManager.shared.cancel(id: a.id) }
            }
        }
        #endif
        if let id {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            labels[id] = nil
            return "\(id) iptal edildi."
        }
        center.removeAllPendingNotificationRequests()
        labels = [:]
        return "Tüm alarmlar ve zamanlayıcılar iptal edildi."
    }

    // MARK: - AlarmKit

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private func authorizeAlarmKit() async throws {
        let manager = AlarmManager.shared
        switch manager.authorizationState {
        case .authorized: return
        case .denied:
            throw ClaudeError(message: "Alarm izni kapalı. Ayarlar > Amca > Alarmlar'dan açılmalı.")
        default:
            let state = try await manager.requestAuthorization()
            if state != .authorized {
                throw ClaudeError(message: "Alarm izni verilmedi.")
            }
        }
    }

    @available(iOS 26.0, *)
    private func attributes(label: String) -> AlarmAttributes<AmcaAlarmData> {
        let stop = AlarmButton(text: "Durdur", textColor: .white, systemImageName: "stop.circle.fill")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(String.LocalizationValue(label)),
                                            stopButton: stop)
        return AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                               metadata: AmcaAlarmData(),
                               tintColor: .orange)
    }

    @available(iOS 26.0, *)
    private func scheduleAlarmKit(hour: Int, minute: Int, date: Date?, weekdays: [Int], label: String) async throws -> String {
        try await authorizeAlarmKit()
        let schedule: Alarm.Schedule
        if let date {
            schedule = .fixed(date)
        } else {
            let map: [Int: Locale.Weekday] = [1: .sunday, 2: .monday, 3: .tuesday, 4: .wednesday,
                                              5: .thursday, 6: .friday, 7: .saturday]
            let days = weekdays.compactMap { map[$0] }
            let time = Alarm.Schedule.Relative.Time(hour: hour, minute: minute)
            schedule = .relative(.init(time: time, repeats: days.isEmpty ? .never : .weekly(days)))
        }
        let id = UUID()
        let config = AlarmManager.AlarmConfiguration<AmcaAlarmData>.alarm(schedule: schedule,
                                                                         attributes: attributes(label: label))
        _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
        labels[id.uuidString] = label
        return id.uuidString
    }

    @available(iOS 26.0, *)
    private func scheduleAlarmKitFixed(_ date: Date, label: String) async throws -> String {
        try await authorizeAlarmKit()
        let id = UUID()
        let config = AlarmManager.AlarmConfiguration<AmcaAlarmData>.alarm(schedule: .fixed(date),
                                                                         attributes: attributes(label: label))
        _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
        labels[id.uuidString] = label
        return id.uuidString
    }

    @available(iOS 26.0, *)
    private func describe(_ schedule: Alarm.Schedule?, formatter: DateFormatter) -> String {
        guard let schedule else { return "?" }
        switch schedule {
        case .fixed(let d):
            return formatter.string(from: d)
        case .relative(let r):
            let t = String(format: "%02d:%02d", r.time.hour, r.time.minute)
            switch r.repeats {
            case .never: return "\(t) (bir kez)"
            case .weekly(let days): return "\(t) (\(days.count == 7 ? "her gün" : "\(days.count) gün/hafta"))"
            @unknown default: return t
            }
        @unknown default:
            return "?"
        }
    }
    #endif

    // MARK: - Bildirim yedeği

    private func ensureNotificationPermission() async throws {
        let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        if !granted { throw ClaudeError(message: "Bildirim izni yok. Ayarlar > Amca > Bildirimler'den açılmalı.") }
    }

    private func notificationContent(title: String, body: String) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        c.interruptionLevel = .timeSensitive
        return c
    }

    private func scheduleNotification(hour: Int, minute: Int, date: Date?, weekdays: [Int], label: String) async throws -> String {
        try await ensureNotificationPermission()
        let content = notificationContent(title: "⏰ Bakkal Amca", body: label)
        let center = UNUserNotificationCenter.current()
        let base = "amca-alarm-\(UUID().uuidString.prefix(8))"

        if let date {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            try await center.add(UNNotificationRequest(identifier: base, content: content,
                                                       trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        } else if weekdays.isEmpty {
            var target = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
            if target <= Date() { target = Calendar.current.date(byAdding: .day, value: 1, to: target) ?? target }
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: target)
            try await center.add(UNNotificationRequest(identifier: base, content: content,
                                                       trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        } else {
            for day in weekdays {
                var comps = DateComponents()
                comps.weekday = day
                comps.hour = hour
                comps.minute = minute
                try await center.add(UNNotificationRequest(identifier: "\(base)-\(day)", content: content,
                                                           trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
            }
        }
        labels[base] = label
        return base
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct AmcaAlarmData: AlarmMetadata {}
#endif
