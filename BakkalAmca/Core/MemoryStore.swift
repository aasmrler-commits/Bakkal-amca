import Foundation

/// Amca'nın kalıcı hafızası: kullanıcı hakkında bilgiler, listeler (alışveriş, yapılacaklar, notlar)
/// ve sohbet geçmişi. Hepsi sadece telefonda saklanır.
@MainActor
final class MemoryStore {
    static let shared = MemoryStore()

    private let defaults = UserDefaults.standard

    // MARK: Hafıza (bilgiler)

    var facts: [String] {
        get { defaults.stringArray(forKey: "memory.facts") ?? [] }
        set { defaults.set(Array(newValue.suffix(200)), forKey: "memory.facts") }
    }

    func remember(_ fact: String) {
        var f = facts
        if !f.contains(where: { $0.caseInsensitiveCompare(fact) == .orderedSame }) { f.append(fact) }
        facts = f
    }

    func forget(_ query: String) -> Int {
        let before = facts.count
        facts = facts.filter { !$0.localizedCaseInsensitiveContains(query) }
        return before - facts.count
    }

    // MARK: Listeler

    var lists: [String: [String]] {
        get { defaults.dictionary(forKey: "memory.lists") as? [String: [String]] ?? [:] }
        set { defaults.set(newValue, forKey: "memory.lists") }
    }

    static func listKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: Locale(identifier: "tr_TR"))
    }

    func add(_ items: [String], to list: String) -> [String] {
        let key = Self.listKey(list)
        var all = lists
        var l = all[key] ?? []
        for i in items where !i.isEmpty && !l.contains(where: { $0.caseInsensitiveCompare(i) == .orderedSame }) {
            l.append(i)
        }
        all[key] = l
        lists = all
        return l
    }

    func remove(_ items: [String], from list: String) -> [String] {
        let key = Self.listKey(list)
        var all = lists
        var l = all[key] ?? []
        l.removeAll { entry in items.contains { entry.localizedCaseInsensitiveContains($0) } }
        all[key] = l.isEmpty ? nil : l
        lists = all
        return l
    }

    func clear(list: String) {
        var all = lists
        all[Self.listKey(list)] = nil
        lists = all
    }

    var summaryForPrompt: String {
        var parts: [String] = []
        let f = facts
        parts.append(f.isEmpty ? "Henüz kullanıcı hakkında kayıtlı bilgi yok."
                               : "Kullanıcı hakkında hatırladıkların:\n" + f.map { "- \($0)" }.joined(separator: "\n"))
        let l = lists
        if !l.isEmpty {
            parts.append("Kayıtlı listeler: " + l.keys.sorted().map { "\($0) (\(l[$0]?.count ?? 0))" }.joined(separator: ", "))
        }
        return parts.joined(separator: "\n")
    }

    // MARK: Sohbet geçmişi (dosyada)

    private func historyURL(_ name: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("\(name).json")
    }

    func saveHistory(_ history: [[String: Any]], name: String = "history") {
        guard let data = try? JSONSerialization.data(withJSONObject: history) else { return }
        try? data.write(to: historyURL(name), options: .atomic)
    }

    func loadHistory(name: String = "history") -> [[String: Any]] {
        guard let data = try? Data(contentsOf: historyURL(name)),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        return arr
    }

    func clearHistory(name: String = "history") {
        try? FileManager.default.removeItem(at: historyURL(name))
    }
}
