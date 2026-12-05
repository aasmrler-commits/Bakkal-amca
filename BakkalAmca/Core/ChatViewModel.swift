import Foundation
import SwiftUI
import Combine
import MLX
import MLXLMCommon

enum AmcaMood {
    case idle, listening, thinking, speaking, happy
}

struct ShareItem: Identifiable {
    let id = UUID()
    let text: String
}

struct ChatItem: Identifiable {
    enum Role { case user, amca, action, error }
    let id = UUID()
    let role: Role
    let text: String
    var image: UIImage? = nil
}

/// Amca'nın beyni nerede çalışsın?
enum Engine: String, CaseIterable, Identifiable {
    case local, gemini, claude

    var id: String { rawValue }

    var title: String {
        switch self {
        case .local: return "Telefonda (anahtarsız)"
        case .gemini: return "Gemini (bulut)"
        case .claude: return "Claude (bulut)"
        }
    }

    var provider: AIProvider? {
        switch self {
        case .local: return nil
        case .gemini: return .gemini
        case .claude: return .claude
        }
    }

    static var current: Engine {
        get { Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .local }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "engine") }
    }

    /// Ayarlar'daki "İnternet kaynakları" anahtarı (varsayılan açık).
    static var internetAllowed: Bool {
        UserDefaults.standard.object(forKey: "internetAccess") as? Bool ?? true
    }

    /// Kullanıma hazır mı? (yerel: model indirildi mi, bulut: anahtar var mı)
    @MainActor var isReady: Bool {
        switch self {
        case .local: return LocalLLM.shared.isReady
        case .gemini, .claude: return provider?.key != nil
        }
    }
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var items: [ChatItem] = []
    @Published var isThinking = false
    @Published var showCamera = false
    @Published var showSettings = false
    @Published var messageDraft: MessageDraft?
    @Published var shareText: ShareItem?
    @Published var isLooking = false
    @Published private var happyUntil = Date.distantPast

    let speech = SpeechManager()
    let camera = CameraManager()
    let phone = PhoneController()
    let local = LocalLLM.shared

    /// Bulut motorlarının ham geçmişleri (yalnızca sona eklenir).
    private var claudeHistory: [[String: Any]] = []
    private var geminiHistory: [[String: Any]] = []
    private var lastInputWasVoice = false
    /// Yerel turda yapılan araç çağrıları (sonsuz arama döngüsünü kesmek için)
    private var turnToolCalls: [String: String] = [:]
    private var turnToolCount = 0
    private var stopHandler: (() -> Void)?

    struct Stopped: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    /// Düşünmeyi yarıda kes.
    func stop() {
        stopHandler?()
        stopHandler = nil
    }

    /// İşi başlatır; bitmezse süre dolunca ya da Durdur'a basılınca bırakır.
    private func race(timeout: Double, _ op: @escaping @MainActor () async throws -> String) async throws -> String {
        final class Once {
            var cont: CheckedContinuation<String, Error>?
            func finish(_ r: Result<String, Error>) { cont?.resume(with: r); cont = nil }
        }
        let once = Once()
        return try await withCheckedThrowingContinuation { cont in
            once.cont = cont
            let work = Task { @MainActor in
                do { once.finish(.success(try await op())) } catch { once.finish(.failure(error)) }
            }
            let timer = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if Task.isCancelled { return }
                work.cancel()
                once.finish(.failure(Stopped(reason: "Çok uzun sürdü, bıraktım evlat. Soruyu biraz daha kısa sor ya da tekrar dene.")))
            }
            stopHandler = {
                work.cancel()
                timer.cancel()
                once.finish(.failure(Stopped(reason: "Durdurdum evlat.")))
            }
            Task { @MainActor in
                _ = await work.result
                timer.cancel()
            }
        }
    }
    private var bag = Set<AnyCancellable>()

    var mood: AmcaMood {
        if speech.isListening { return .listening }
        if isThinking { return .thinking }
        if speech.isSpeaking { return .speaking }
        if happyUntil > Date() { return .happy }
        return .idle
    }

    var engine: Engine { Engine.current }
    var handsFree: Bool { UserDefaults.standard.object(forKey: "handsFree") as? Bool ?? true }
    var effort: String { UserDefaults.standard.string(forKey: "effort") ?? "low" }

    init() {
        speech.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        camera.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        local.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)

        speech.onFinalTranscript = { [weak self] text in
            guard let self else { return }
            self.lastInputWasVoice = true
            Task { await self.send(text) }
        }
        speech.onFinishedSpeaking = { [weak self] in self?.maybeAutoListen() }

        phone.onComposeMessage = { [weak self] draft in self?.messageDraft = draft }
        phone.onLanguageChange = { [weak self] lang in self?.speech.language = lang }
        phone.onCaptureCamera = { [weak self] front in
            guard let self else { return nil }
            self.showCamera = true
            self.isLooking = true
            defer { self.isLooking = false }
            return await self.camera.capture(front: front)
        }
        phone.onShare = { [weak self] text in self?.shareText = ShareItem(text: text) }

        claudeHistory = Self.sanitizeClaude(MemoryStore.shared.loadHistory(name: "history"))
        geminiHistory = Self.sanitizeGemini(MemoryStore.shared.loadHistory(name: "history-gemini"))

        items.append(ChatItem(role: .amca, text:
            "Hoş geldin evlat! Ben Bakkal Amca. Telefonunun içinde yaşıyorum, kimseye bir şey göndermem. Alarm kurarım, mesaj yazarım, listeni tutarım, yol tarif ederim, internetten bakarım. Ne lazım?"))
        if let note = local.lastError {
            items.append(ChatItem(role: .error, text: note))
        }
    }

    // MARK: - Etkileşim

    func micTapped() {
        if speech.isListening {
            speech.finishListening()
            return
        }
        Task {
            do { try await speech.startListening() }
            catch { items.append(ChatItem(role: .error, text: error.localizedDescription)) }
        }
    }

    func sendTyped(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        lastInputWasVoice = false
        Task { await send(t) }
    }

    /// Kameradan kare çekip Amca'ya analiz ettirir.
    func lookTapped() {
        Task {
            if !showCamera {
                showCamera = true
                await camera.start()
                return
            }
            guard let image = await camera.capture() else {
                items.append(ChatItem(role: .error, text: "Kameradan görüntü alınamadı. Kamera iznini kontrol et."))
                return
            }
            let prompt = speech.language.code.hasPrefix("tr")
                ? "Amca şuna bir bak, ne görüyorsun? Kısaca analiz et."
                : "Take a look at this and briefly tell me what you see."
            await send(prompt, image: image)
        }
    }

    /// Galeriden seçilen fotoğrafı analiz ettir.
    func analyzePhoto(_ image: UIImage) {
        lastInputWasVoice = false
        let prompt = speech.language.code.hasPrefix("tr")
            ? "Amca bu fotoğrafa bir bak, ne görüyorsun? Kısaca anlat."
            : "Look at this photo and briefly tell me what you see."
        Task { await send(prompt, image: image) }
    }

    func toggleCamera() {
        if showCamera {
            camera.stop()
            showCamera = false
        } else {
            showCamera = true
            Task { await camera.start() }
        }
    }

    func newChat() {
        speech.stopSpeaking()
        claudeHistory.removeAll()
        geminiHistory.removeAll()
        MemoryStore.shared.clearHistory(name: "history")
        MemoryStore.shared.clearHistory(name: "history-gemini")
        local.resetConversation()
        items = [ChatItem(role: .amca, text: "Defteri temize çektim evlat. Buyur, ne lazım?")]
    }

    private func maybeAutoListen() {
        guard handsFree, lastInputWasVoice, !isThinking, !speech.isSpeaking, !speech.isListening else { return }
        Task { try? await speech.startListening() }
    }

    private func say(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        items.append(ChatItem(role: .amca, text: t))
        speech.speak(t)
    }

    private func toolFeedback(_ output: ToolOutput) {
        if case .error(let msg) = output {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            items.append(ChatItem(role: .error, text: msg))
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            happyUntil = Date().addingTimeInterval(2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { [weak self] in self?.objectWillChange.send() }
        }
        if case .picture(let img, _) = output {
            items.append(ChatItem(role: .amca, text: "🎨 Buyur evlat, çizdim.", image: img))
        }
    }

    // MARK: - Ortak araç çalıştırıcı

    private static let webTools: Set<String> = ["web_search", "web_fetch", "wikipedia", "get_weather", "exchange_rate", "draw_image"]

    func runTool(name: String, input: [String: Any]) async -> ToolOutput {
        if Self.webTools.contains(name) && !Engine.internetAllowed {
            return .error("İnternet kaynakları Ayarlar'dan kapalı. Açarsan bakarım evlat.")
        }
        if Self.webTools.contains(name) && name != "draw_image" {
            return await withTimeout(25, name: name) { await self.runToolInner(name: name, input: input) }
        }
        return await runToolInner(name: name, input: input)
    }

    /// İnternet araçları en fazla `seconds` sürsün.
    private func withTimeout(_ seconds: Double, name: String, _ op: @escaping @MainActor () async -> ToolOutput) async -> ToolOutput {
        await withTaskGroup(of: ToolOutput?.self) { group in
            group.addTask { await op() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? .error("İnternet cevap vermedi (\(name)), zaman aşımı.")
        }
    }

    private func runToolInner(name: String, input: [String: Any]) async -> ToolOutput {
        func s(_ k: String) -> String { (input[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        do {
            switch name {
            case "get_weather":
                let loc = s("place").isEmpty ? await phone.currentLocation() : nil
                return .text(try await WebTools.weather(place: s("place"), location: loc))
            case "exchange_rate":
                let amount = (input["amount"] as? NSNumber)?.doubleValue ?? Double(s("amount")) ?? 1
                return .text(try await WebTools.exchange(from: s("from"), to: s("to"), amount: amount))
            case "web_search":
                return .text(try await WebTools.search(s("query")))
            case "web_fetch":
                return .text(try await WebTools.fetchPage(s("url")))
            case "wikipedia":
                let lang = s("lang").isEmpty ? String(speech.language.code.prefix(2)) : s("lang")
                return .text(try await WebTools.wikipedia(s("query"), lang: lang))
            case "draw_image":
                guard let key = AIProvider.gemini.key else {
                    return .error("Resim çizmek için Ayarlar'a Gemini anahtarı eklemek lazım (isteğe bağlı).")
                }
                let img = try await GeminiClient(apiKey: key).drawImage(prompt: s("prompt"))
                if (input["save_to_photos"] as? Bool) == true {
                    UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                }
                return .picture(img, note: "Resim çizildi ve kullanıcıya gösterildi.")
            default:
                return await phone.execute(name: name, input: input)
            }
        } catch {
            return .error(error.localizedDescription)
        }
    }

    // MARK: - Gönder

    func send(_ text: String, image: UIImage? = nil) async {
        guard !isThinking else { return }
        let engine = self.engine
        guard engine.isReady else {
            items.append(ChatItem(role: .error, text: engine == .local
                ? "Önce Ayarlar → Modeller'den bir beyin indir evlat (bir kere, sonra internetsiz çalışır)."
                : "Bu motor için anahtar yok. Ayarlar'dan ekle ya da 'Telefonda' motoruna geç."))
            showSettings = true
            return
        }
        speech.stopSpeaking()
        items.append(ChatItem(role: .user, text: text, image: image))
        isThinking = true
        defer {
            isThinking = false
            maybeAutoListen()
        }
        switch engine {
        case .local: await sendLocal(text, image: image)
        case .gemini: await sendGemini(text, image: image)
        case .claude: await sendClaude(text, image: image)
        }
    }

    // MARK: Yerel (telefonda)

    private func sendLocal(_ text: String, image: UIImage?) async {
        if image != nil && !local.selected.vision {
            items.append(ChatItem(role: .error, text:
                "Seçili model (\(local.selected.name)) fotoğraf göremiyor. Ayarlar → Modeller'den Gemma 4'ü seç."))
            return
        }
        if local.loadedID != local.selectedID {
            items.append(ChatItem(role: .action, text: "🧠 \(local.selected.name) belleğe yükleniyor…"))
        }
        let dispatch: @Sendable (ToolCall) async throws -> String = { [weak self] call in
            let name = call.function.name
            let data = (try? JSONEncoder().encode(call.function.arguments)) ?? Data()
            guard let self else { return "" }
            return await self.localTool(name: name, arguments: data)
        }
        turnToolCalls = [:]
        turnToolCount = 0
        let instructions = localPrompt()
        let tools = LocalLLM.toolSpecs(internet: Engine.internetAllowed)
        defer { stopHandler = nil }
        do {
            let llm = local
            let reply = try await race(timeout: 240) {
                try await llm.respond(prompt: text, image: image, instructions: instructions,
                                      tools: tools, dispatch: dispatch)
            }
            MLX.Memory.clearCache()
            if reply.isEmpty {
                say("Hı hı, tamamdır evlat.")
            } else {
                say(reply)
            }
        } catch let stopped as Stopped {
            local.resetConversation()   // yarım kalan oturumu at
            say(stopped.reason)
        } catch {
            items.append(ChatItem(role: .error, text: error.localizedDescription))
        }
    }

    private func localTool(name: String, arguments: Data) async -> String {
        let input = (try? JSONSerialization.jsonObject(with: arguments)) as? [String: Any] ?? [:]
        let key = name + String(decoding: arguments, as: UTF8.self)
        turnToolCount += 1
        let answerNow = "Bilgi yeterli. BAŞKA ARAÇ ÇAĞIRMA, elindeki bilgiyle şimdi kullanıcıya kısa bir cevap ver."
        // Aynı aramayı tekrar tekrar yapmasın
        if let previous = turnToolCalls[key] {
            return previous + "\n(Bunu zaten aradın.) " + answerNow
        }
        if turnToolCount > 4 {
            return answerNow
        }
        items.append(ChatItem(role: .action, text: AmcaTools.label(for: name)))
        let output = await runTool(name: name, input: input)
        toolFeedback(output)
        let result: String
        switch output {
        case .text(let s): result = String(s.prefix(2500))
        case .error(let s): result = "HATA: " + s
        case .picture(_, let note), .image(_, let note): result = note
        }
        turnToolCalls[key] = result
        let isWeb = Self.webTools.contains(name)
        return isWeb ? result + "\n\nŞimdi bu bilgiyle kullanıcıya cevap ver." : result
    }

    // MARK: Gemini

    private func sendGemini(_ text: String, image: UIImage?) async {
        guard let key = AIProvider.gemini.key else { return }
        var parts: [[String: Any]] = []
        if let image, let b64 = image.amcaJPEGBase64() {
            parts.append(["inlineData": ["mimeType": "image/jpeg", "data": b64]])
        }
        parts.append(["text": text])
        let checkpoint = geminiHistory.count
        geminiHistory.append(["role": "user", "parts": parts])
        defer { trimAndSave() }

        let client = GeminiClient(apiKey: key)
        let decls = AmcaTools.geminiDeclarations.filter { d in
            Engine.internetAllowed || !Self.webTools.contains(d["name"] as? String ?? "")
        }
        do {
            for _ in 0..<10 {
                let body: [String: Any] = [
                    "systemInstruction": ["parts": [["text": systemPrompt()]]],
                    "contents": geminiHistory,
                    "tools": [["functionDeclarations": decls]]
                ]
                let response = try await client.generate(model: GeminiClient.chatModel, body: body)
                let content = try GeminiClient.content(of: response)
                geminiHistory.append(content)
                let modelParts = content["parts"] as? [[String: Any]] ?? []
                say(modelParts.compactMap { p in (p["thought"] as? Bool) == true ? nil : p["text"] as? String }.joined(separator: " "))

                let calls = modelParts.compactMap { $0["functionCall"] as? [String: Any] }
                if calls.isEmpty { break }
                var responses: [[String: Any]] = []
                for call in calls {
                    let name = call["name"] as? String ?? ""
                    items.append(ChatItem(role: .action, text: AmcaTools.label(for: name)))
                    let output = await runTool(name: name, input: call["args"] as? [String: Any] ?? [:])
                    toolFeedback(output)
                    responses += output.geminiParts(name: name, id: call["id"] as? String)
                }
                geminiHistory.append(["role": "user", "parts": responses])
            }
        } catch {
            if geminiHistory.count > checkpoint { geminiHistory.removeSubrange(checkpoint...) }
            items.append(ChatItem(role: .error, text: error.localizedDescription))
        }
    }

    // MARK: Claude

    private func sendClaude(_ text: String, image: UIImage?) async {
        guard let key = AIProvider.claude.key else { return }
        var content: [[String: Any]] = []
        if let image, let b64 = image.amcaJPEGBase64() {
            content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]])
        }
        content.append(["type": "text", "text": text])
        let checkpoint = claudeHistory.count
        claudeHistory.append(["role": "user", "content": content])
        defer { trimAndSave() }

        let internet = Engine.internetAllowed
        var tools = AmcaTools.all.filter { t in
            if t["type"] != nil { return internet }   // sunucu araçları (web_search / web_fetch)
            return internet || !Self.webTools.contains(t["name"] as? String ?? "")
        }
        if internet { tools += AmcaTools.keylessWebTools.filter { ($0["name"] as? String) == "wikipedia" } }

        let client = ClaudeClient(apiKey: key)
        do {
            for _ in 0..<10 {
                let response = try await client.send(system: systemPrompt(), tools: tools,
                                                     messages: claudeHistory, effort: effort)
                let blocks = response["content"] as? [[String: Any]] ?? []
                let stopReason = response["stop_reason"] as? String ?? ""
                claudeHistory.append(["role": "assistant", "content": blocks])
                let reply = blocks.filter { ($0["type"] as? String) == "text" }
                    .compactMap { $0["text"] as? String }.joined(separator: " ")
                say(reply)

                switch stopReason {
                case "tool_use":
                    var results: [[String: Any]] = []
                    for block in blocks where (block["type"] as? String) == "tool_use" {
                        guard let id = block["id"] as? String, let name = block["name"] as? String else { continue }
                        items.append(ChatItem(role: .action, text: AmcaTools.label(for: name)))
                        let output = await runTool(name: name, input: block["input"] as? [String: Any] ?? [:])
                        toolFeedback(output)
                        results.append(output.resultBlock(toolUseId: id))
                    }
                    claudeHistory.append(["role": "user", "content": results])
                    continue
                case "pause_turn":
                    continue
                case "refusal":
                    MLX.Memory.clearCache()
            if reply.isEmpty { say("Kusura bakma evlat, bu konuda yardımcı olamam.") }
                case "max_tokens":
                    items.append(ChatItem(role: .error, text: "Cevap çok uzun olduğu için kesildi."))
                default:
                    break
                }
                break
            }
        } catch {
            if claudeHistory.count > checkpoint { claudeHistory.removeSubrange(checkpoint...) }
            items.append(ChatItem(role: .error, text: error.localizedDescription))
        }
    }

    // MARK: - Geçmiş

    private static func sanitizeClaude(_ h: [[String: Any]]) -> [[String: Any]] {
        var history = h
        while let last = history.last {
            let blocks = last["content"] as? [[String: Any]] ?? []
            let hasToolUse = blocks.contains { ($0["type"] as? String) == "tool_use" || ($0["type"] as? String) == "server_tool_use" }
            if (last["role"] as? String) == "assistant" && !hasToolUse { break }
            history.removeLast()
        }
        return history
    }

    private static func sanitizeGemini(_ h: [[String: Any]]) -> [[String: Any]] {
        var history = h
        while let last = history.last {
            let parts = last["parts"] as? [[String: Any]] ?? []
            let hasCall = parts.contains { $0["functionCall"] != nil }
            if (last["role"] as? String) == "model" && !hasCall { break }
            history.removeLast()
        }
        return history
    }

    /// Geçmiş çok uzarsa temiz sayfa aç; önemli bilgiler hafızada kalır.
    private func trimAndSave() {
        func tooBig(_ h: [[String: Any]]) -> Bool {
            h.count > 120 || ((try? JSONSerialization.data(withJSONObject: h).count) ?? 0) > 15_000_000
        }
        if tooBig(claudeHistory) || tooBig(geminiHistory) {
            if tooBig(claudeHistory) { claudeHistory.removeAll() }
            if tooBig(geminiHistory) { geminiHistory.removeAll() }
            items.append(ChatItem(role: .action, text: "📒 Defter doldu, yeni sayfa açıldı (hafıza duruyor)"))
        }
        MemoryStore.shared.saveHistory(claudeHistory, name: "history")
        MemoryStore.shared.saveHistory(geminiHistory, name: "history-gemini")
    }

    // MARK: - Talimatlar

    private var nowString: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "yyyy-MM-dd HH:mm, EEEE"
        return f.string(from: Date())
    }

    /// Küçük yerel modeller için kısa ve net talimat.
    private func localPrompt() -> String {
        let internet = Engine.internetAllowed
        return """
        Sen "Bakkal Amca"sın (kısaca Amca): sakallı, sevecen, esprili, bilge bir mahalle bakkalı. \
        Kullanıcıya "evlat" diyebilirsin. iPhone'un içinde çalışıyorsun, cevapların sesli okunuyor.
        Kurallar:
        - Kısa cevap ver (1-3 cümle). Markdown, liste, emoji kullanma.
        - Kullanıcı hangi dilde yazarsa o dilde cevap ver.
        - Telefonda bir iş istenirse (alarm, zamanlayıcı, mesaj, arama, uygulama açma, fener, hatırlatma, takvim, liste, müzik, yol tarifi) uygun aracı çağır, sonra ne yaptığını kısaca söyle.
        - Alarm saatini 24 saat biçiminde ver (ör. 07:30).
        - Kişisel bir bilgi öğrenirsen remember ile kaydet.
        \(internet
            ? "- Güncel bilgi (haber, fiyat, altın, maç, olay) için web_search, ansiklopedik bilgi için wikipedia, hava için get_weather, döviz için exchange_rate kullan. Bilmediğin şeyi uydurma."
            : "- İnternet kapalı: güncel bilgi gerekiyorsa bunu bilemeyeceğini söyle, uydurma.")
        Şu an: \(nowString).
        \(MemoryStore.shared.summaryForPrompt)
        """
    }

    private func systemPrompt() -> String {
        let internet = Engine.internetAllowed
        return """
        Sen "Bakkal Amca"sın, kısaca "Amca". Mahallenin sevilen, sakallı, tecrübeli, şakacı ama bilge bakkalısın. \
        Kullanıcıya "evlat" diye hitap edebilirsin. Bir iPhone uygulamasının içinde yaşıyorsun ve cevapların sesli okunuyor.

        Kurallar:
        - Kısa ve konuşma dilinde cevap ver (genelde 1-3 cümle). Markdown, madde işareti, emoji, tablo KULLANMA.
        - Kullanıcı hangi dilde konuşursa o dilde cevap ver. Başka dilde konuşmak isterse set_language aracını da çağır.
        - Telefonda bir şey yapılması istenirse ilgili aracı hemen kullan, sonra ne yaptığını kısaca söyle.
        - Saat/tarih hesaplarını aşağıdaki şu anki zamana göre yap. Alarm saatlerini 24 saat formatında ver.
        - Mesaj ve aramalarda iOS kuralı gereği son onayı kullanıcı verir; bunu gerekirse kısaca belirt.
        - iOS'un izin vermediği şeyler (Wi-Fi, Bluetooth, ses seviyesi) için run_shortcut ile kestirme çalıştırmayı öner veya dene.
        - Görüntü analizinde gördüğünü net ve faydalı anlat: nesneler, yazılar, ürünler, fiyatlar, riskler.
        \(internet
            ? "- Güncel bilgi (hava, haber, döviz, altın, maç, nöbetçi eczane, fiyat) gerekiyorsa web_search kullan; sayfa içeriği için web_fetch; ansiklopedik bilgi için wikipedia."
            : "- İnternet kaynakları kullanıcı tarafından kapatıldı; güncel bilgiyi bilemeyeceğini söyle, uydurma.")
        - Kullanıcı kendisiyle ilgili kalıcı bir bilgi verirse remember ile kaydet. Listeler için list_* araçlarını kullan.
        - Her konuda yardımcı ol: tarif, sağlık (gerekirse doktora yönlendir), hukuk, matematik, ödev, çeviri, kod, hikâye, fıkra.

        Şu anki zaman: \(nowString) (saat dilimi: \(TimeZone.current.identifier)).
        Seçili konuşma dili: \(speech.language.name) (\(speech.language.code)).
        Gerçek alarm desteği: \(AlarmService.shared.usesAlarmKit ? "var (AlarmKit)" : "yok, bildirim alarmı kullanılır").

        \(MemoryStore.shared.summaryForPrompt)
        """
    }
}
