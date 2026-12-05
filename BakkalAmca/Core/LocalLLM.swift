import Foundation
import UIKit
import CoreImage
import MLX
import MLXLMCommon
import os
import MLXLLM
import MLXVLM

/// İndirilebilir yerel model (Ollama'daki gibi).
struct LocalModelInfo: Identifiable, Hashable {
    let id: String      // Hugging Face deposu
    let name: String
    let note: String
    let vision: Bool
}

enum LocalCatalog {
    static let all: [LocalModelInfo] = [
        .init(id: "mlx-community/Qwen3.5-2B-4bit", name: "Qwen 3.5 2B",
              note: "Önerilen • hızlı • komutları iyi anlar", vision: false),
        .init(id: "mlx-community/Qwen3.5-0.8B-4bit", name: "Qwen 3.5 0.8B",
              note: "Çok küçük • eski iPhone'lar için", vision: false),
        .init(id: "mlx-community/gemma-4-e2b-it-4bit", name: "Gemma 4 E2B",
              note: "Türkçesi iyi • fotoğraf görür • 8 GB RAM ister", vision: true),
        .init(id: "mlx-community/gemma-4-e4b-it-4bit", name: "Gemma 4 E4B",
              note: "Daha akıllı • yeni iPhone ister • fotoğraf görür", vision: true),
        .init(id: "mlx-community/Qwen3-4B-4bit", name: "Qwen 3 4B",
              note: "Akıllı ama yavaş", vision: false),
        .init(id: "mlx-community/Llama-3.2-3B-Instruct-4bit", name: "Llama 3.2 3B",
              note: "Dengeli", vision: false),
        .init(id: "mlx-community/Qwen3-1.7B-4bit", name: "Qwen 3 1.7B",
              note: "Küçük ve hızlı", vision: false),
        .init(id: "mlx-community/Llama-3.2-1B-Instruct-4bit", name: "Llama 3.2 1B",
              note: "En küçük • Türkçesi zayıf", vision: false)
    ]

    static func info(_ id: String) -> LocalModelInfo {
        all.first { $0.id == id }
            ?? .init(id: id, name: id.components(separatedBy: "/").last ?? id, note: "Özel model", vision: false)
    }
}

/// Telefonda çalışan dil modeli (MLX). API anahtarı yok, veri telefondan çıkmaz.
@MainActor
final class LocalLLM: ObservableObject {
    static let shared = LocalLLM()

    @Published var selectedID: String {
        didSet { UserDefaults.standard.set(selectedID, forKey: "local.model"); unload() }
    }
    @Published private(set) var downloadedIDs: [String] {
        didSet { UserDefaults.standard.set(downloadedIDs, forKey: "local.downloaded") }
    }
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var busyID: String?
    @Published private(set) var loadedID: String?
    @Published private(set) var sizes: [String: Int64] = [:]
    @Published var lastError: String?

    private var container: ModelContainer?
    private var session: ChatSession?
    private var turns = 0

    var selected: LocalModelInfo { LocalCatalog.info(selectedID) }
    var isReady: Bool { downloadedIDs.contains(selectedID) && !crashedIDs.contains(selectedID) }

    /// Bu telefonda yüklenirken uygulamayı kapatan (belleğe sığmayan) modeller.
    @Published private(set) var crashedIDs: [String] {
        didSet { UserDefaults.standard.set(crashedIDs, forKey: "local.crashed") }
    }

    private init() {
        let d = UserDefaults.standard
        selectedID = d.string(forKey: "local.model") ?? LocalCatalog.all[0].id
        downloadedIDs = d.stringArray(forKey: "local.downloaded") ?? []
        crashedIDs = d.stringArray(forKey: "local.crashed") ?? []
        // Önceki yükleme yarıda kaldıysa uygulama bellek yüzünden kapanmıştır
        if let id = d.string(forKey: "local.loading") {
            d.removeObject(forKey: "local.loading")
            if !crashedIDs.contains(id) { crashedIDs.append(id) }
            if !downloadedIDs.contains(id) { downloadedIDs.append(id) }   // dosyalar inmişti
            lastError = "\(LocalCatalog.info(id).name) bu telefonun belleğine sığmadı, uygulama kapandı. Daha küçük bir model seç (Qwen 3.5 2B veya 0.8B)."
            if let other = downloadedIDs.first(where: { !crashedIDs.contains($0) }) {
                selectedID = other
            }
            d.set(crashedIDs, forKey: "local.crashed")
            d.set(downloadedIDs, forKey: "local.downloaded")
            d.set(selectedID, forKey: "local.model")
        }
        // GPU önbelleğini küçük tut (iOS bellek sınırı)
        MLX.Memory.cacheLimit = 32 * 1024 * 1024
    }

    /// Uygulamanın kullanabileceği boş bellek (bayt).
    static var availableMemory: Int64 { Int64(os_proc_available_memory()) }

    /// Model bu telefonda çalışır mı? (boyut bilinmiyorsa nil)
    func fits(_ id: String) -> Bool? {
        guard let size = sizes[id] else { return nil }
        let free = Self.availableMemory
        guard free > 0 else { return nil }
        return Double(size) * 1.25 + 300_000_000 < Double(free)
    }

    // MARK: - Boyut (Hugging Face'ten)

    func fetchSize(_ id: String) async {
        guard sizes[id] == nil,
              let url = URL(string: "https://huggingface.co/api/models/\(id)/tree/main") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let files = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return }
        let total = files.reduce(Int64(0)) { sum, f in
            let lfs = (f["lfs"] as? [String: Any])?["size"] as? NSNumber
            return sum + (lfs ?? (f["size"] as? NSNumber) ?? 0).int64Value
        }
        if total > 0 { sizes[id] = total }
    }

    // MARK: - İndir / yükle / sil

    /// Modeli indirir (gerekirse) ve belleğe yükler.
    @discardableResult
    func load(_ id: String) async throws -> ModelContainer {
        if loadedID == id, let container { return container }
        if crashedIDs.contains(id) {
            throw ClaudeError(message: "\(LocalCatalog.info(id).name) bu telefonda belleğe sığmadı. Ayarlar → Modeller'den daha küçük bir model seç (ya da silip yeniden dene).")
        }
        busyID = id
        lastError = nil
        defer { busyID = nil }
        unload()
        MLX.Memory.clearCache()
        await fetchSize(id)
        if fits(id) == false, let size = sizes[id] {
            let f = { (b: Int64) in ByteCountFormatter.string(fromByteCount: b, countStyle: .memory) }
            lastError = "\(LocalCatalog.info(id).name) (\(f(size))) bu telefonun boş belleğine (\(f(Self.availableMemory))) sığmaz. Daha küçük bir model seç."
            throw ClaudeError(message: lastError!)
        }
        progress[id] = downloadedIDs.contains(id) ? 1 : 0
        // Yükleme sırasında uygulama kapanırsa bir dahaki açılışta anlayalım
        UserDefaults.standard.set(id, forKey: "local.loading")
        UserDefaults.standard.synchronize()
        defer { UserDefaults.standard.removeObject(forKey: "local.loading") }
        let config = ModelConfiguration(id: id)
        do {
            let c = try await HubBridge.loadContainer(config) { [weak self] fraction in
                Task { @MainActor in self?.progress[id] = fraction }
            }
            container = c
            loadedID = id
            MLX.Memory.clearCache()
            progress[id] = 1
            if !downloadedIDs.contains(id) { downloadedIDs.append(id) }
            return c
        } catch {
            progress[id] = nil
            lastError = "Model yüklenemedi: \(error.localizedDescription)"
            throw ClaudeError(message: lastError!)
        }
    }

    func unload() {
        session = nil
        container = nil
        loadedID = nil
    }

    /// İndirilen dosyaları siler.
    func delete(_ id: String) {
        if loadedID == id { unload() }
        let fm = FileManager.default
        let needleA = "models--" + id.replacingOccurrences(of: "/", with: "--")
        let needleB = id
        let roots = [FileManager.SearchPathDirectory.cachesDirectory, .documentDirectory, .applicationSupportDirectory]
            .compactMap { fm.urls(for: $0, in: .userDomainMask).first }
        for root in roots {
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
            var toRemove: [URL] = []
            for case let url as URL in e {
                let p = url.path
                if url.lastPathComponent == needleA || p.hasSuffix("/" + needleB) {
                    toRemove.append(url)
                    e.skipDescendants()
                }
            }
            toRemove.forEach { try? fm.removeItem(at: $0) }
        }
        downloadedIDs.removeAll { $0 == id }
        crashedIDs.removeAll { $0 == id }
        progress[id] = nil
    }

    // MARK: - Sohbet

    func resetConversation() { session = nil; turns = 0 }

    func respond(prompt: String,
                 image: UIImage?,
                 instructions: String,
                 tools: [ToolSpec],
                 dispatch: @escaping @Sendable (ToolCall) async throws -> String) async throws -> String {
        let c = try await load(selectedID)
        // Küçük modelin belleği dolmasın: birkaç turda bir temiz sayfa
        if turns >= 10 { session = nil }
        if session == nil {
            turns = 0
            var params = GenerateParameters()
            params.maxTokens = 768
            params.temperature = 0.6
            session = ChatSession(c,
                                  instructions: instructions,
                                  generateParameters: params,
                                  additionalContext: ["enable_thinking": false],
                                  tools: tools.isEmpty ? nil : tools,
                                  toolDispatch: tools.isEmpty ? nil : dispatch)
        }
        guard let session else { throw ClaudeError(message: "Oturum açılamadı") }
        turns += 1
        let raw: String
        if let image, selected.vision, let ci = CIImage(image: image) {
            raw = try await session.respond(to: prompt, image: .ciImage(ci))
        } else {
            raw = try await session.respond(to: prompt)
        }
        return Self.clean(raw)
    }

    /// <think> bloklarını ve kalan özel işaretleri temizler.
    static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<think>[\\s\\S]*?</think>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "<\\|[^|]*\\|>", with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Araç tanımları

    /// Yerel model için seçilmiş araç listesi (küçük modeller az ve net araçla daha iyi çalışır).
    static func toolSpecs(internet: Bool) -> [ToolSpec] {
        var allowed: Set<String> = [
            "set_alarm", "set_timer", "list_alarms", "cancel_alarms",
            "send_message", "make_call", "find_contact", "open_app", "run_shortcut",
            "flashlight", "set_brightness", "device_status",
            "add_reminder", "add_calendar_event", "list_calendar_events", "list_reminders",
            "remember", "forget", "list_add", "list_remove", "list_show",
            "get_location", "navigate", "play_music", "music_control",
            "clipboard", "share", "set_language"
        ]
        if internet { allowed.formUnion(["get_weather", "exchange_rate"]) }
        var defs = AmcaTools.all.filter { t in
            guard t["type"] == nil, let n = t["name"] as? String else { return false }
            return allowed.contains(n)
        }
        if internet { defs += AmcaTools.keylessWebTools }
        return defs.compactMap { t -> ToolSpec? in
            guard let name = t["name"] as? String else { return nil }
            var fn: [String: Any] = ["name": name, "description": t["description"] as? String ?? ""]
            if let schema = t["input_schema"] as? [String: Any] { fn["parameters"] = schema }
            return toSendable(["type": "function", "function": fn]) as? ToolSpec
        }
    }

    static func toSendable(_ v: Any) -> any Sendable {
        switch v {
        case let s as String: return s
        case let b as Bool: return b
        case let i as Int: return i
        case let d as Double: return d
        case let d as [String: Any]: return d.mapValues { toSendable($0) } as [String: any Sendable]
        case let a as [Any]: return a.map { toSendable($0) } as [any Sendable]
        default: return String(describing: v)
        }
    }

    /// Araç çağrısı argümanlarını sözlüğe çevirir.
    nonisolated static func arguments(of call: ToolCall) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(call.function.arguments),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return dict
    }
}
