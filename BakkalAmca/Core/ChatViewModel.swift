import Foundation
import SwiftUI
import Combine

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

    /// Claude'a gönderilen ham geçmiş (yalnızca sona eklenir, düzenlenmez).
    private var history: [[String: Any]] = []
    private var lastInputWasVoice = false
    private var bag = Set<AnyCancellable>()

    var mood: AmcaMood {
        if speech.isListening { return .listening }
        if isThinking { return .thinking }
        if speech.isSpeaking { return .speaking }
        if happyUntil > Date() { return .happy }
        return .idle
    }

    var handsFree: Bool { UserDefaults.standard.bool(forKey: "handsFree") }
    var effort: String { UserDefaults.standard.string(forKey: "effort") ?? "low" }

    static var apiKey: String? {
        if let k = Keychain.get(Keychain.apiKeyAccount), !k.isEmpty { return k }
        let built = BuiltInSecrets.anthropicAPIKey
        return built.isEmpty ? nil : built
    }

    init() {
        speech.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        camera.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)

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

        history = MemoryStore.shared.loadHistory()
        // Yarım kalmış bir tur varsa (uygulama kapanmışsa) sondan temizle
        while let last = history.last {
            let blocks = last["content"] as? [[String: Any]] ?? []
            let hasToolUse = blocks.contains { ($0["type"] as? String) == "tool_use" || ($0["type"] as? String) == "server_tool_use" }
            if (last["role"] as? String) == "assistant" && !hasToolUse { break }
            history.removeLast()
        }
        let welcome = history.isEmpty
            ? "Hoş geldin evlat! Ben Bakkal Amca. Konuş benimle: alarm kurarım, mesaj yazarım, kameradan bakarım, listeni tutarım, yol tarif ederim, internetten bakarım. Ne lazım?"
            : "Gene geldin evlat, kaldığımız yerden devam. Ne lazım?"
        items.append(ChatItem(role: .amca, text: welcome))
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
        history.removeAll()
        MemoryStore.shared.clearHistory()
        items = [ChatItem(role: .amca, text: "Defteri temize çektim evlat. Buyur, ne lazım?")]
    }

    private func maybeAutoListen() {
        guard handsFree, lastInputWasVoice, !isThinking, !speech.isSpeaking, !speech.isListening else { return }
        Task { try? await speech.startListening() }
    }

    // MARK: - Claude döngüsü

    func send(_ text: String, image: UIImage? = nil) async {
        guard let key = Self.apiKey else {
            items.append(ChatItem(role: .error, text: "Önce Ayarlar'dan Claude API anahtarını gir evlat."))
            showSettings = true
            return
        }
        guard !isThinking else { return }
        speech.stopSpeaking()

        var content: [[String: Any]] = []
        if let image, let b64 = image.amcaJPEGBase64() {
            content.append(["type": "image",
                            "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]])
        }
        content.append(["type": "text", "text": text])

        let checkpoint = history.count
        history.append(["role": "user", "content": content])
        items.append(ChatItem(role: .user, text: text, image: image))

        isThinking = true
        defer {
            isThinking = false
            trimAndSaveHistory()
            maybeAutoListen()
        }

        let client = ClaudeClient(apiKey: key)
        do {
            for _ in 0..<10 {
                let response = try await client.send(system: systemPrompt(),
                                                     tools: AmcaTools.all,
                                                     messages: history,
                                                     effort: effort)
                let blocks = response["content"] as? [[String: Any]] ?? []
                let stopReason = response["stop_reason"] as? String ?? ""

                // Asistan yanıtını DEĞİŞTİRMEDEN geçmişe ekle (thinking blokları dahil)
                history.append(["role": "assistant", "content": blocks])

                let reply = blocks
                    .filter { ($0["type"] as? String) == "text" }
                    .compactMap { $0["text"] as? String }
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !reply.isEmpty {
                    items.append(ChatItem(role: .amca, text: reply))
                    speech.speak(reply)
                }

                switch stopReason {
                case "tool_use":
                    var results: [[String: Any]] = []
                    for block in blocks where (block["type"] as? String) == "tool_use" {
                        guard let id = block["id"] as? String, let name = block["name"] as? String else { continue }
                        let input = block["input"] as? [String: Any] ?? [:]
                        items.append(ChatItem(role: .action, text: AmcaTools.label(for: name)))
                        let output = await phone.execute(name: name, input: input)
                        if case .error(let msg) = output {
                            UINotificationFeedbackGenerator().notificationOccurred(.error)
                            items.append(ChatItem(role: .error, text: msg))
                        } else {
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            happyUntil = Date().addingTimeInterval(2)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { [weak self] in self?.objectWillChange.send() }
                        }
                        results.append(output.resultBlock(toolUseId: id))
                    }
                    history.append(["role": "user", "content": results])
                    continue
                case "pause_turn":
                    continue // sunucu aracı (web araması) devam ediyor
                case "refusal":
                    if reply.isEmpty {
                        let msg = "Kusura bakma evlat, bu konuda yardımcı olamam."
                        items.append(ChatItem(role: .amca, text: msg))
                        speech.speak(msg)
                    }
                case "max_tokens":
                    items.append(ChatItem(role: .error, text: "Cevap çok uzun olduğu için kesildi."))
                default:
                    break
                }
                break
            }
        } catch {
            // Yarım kalan turu geri al ki geçmiş geçerli kalsın
            if history.count > checkpoint { history.removeSubrange(checkpoint...) }
            items.append(ChatItem(role: .error, text: error.localizedDescription))
        }
    }

    /// Geçmiş çok uzarsa (çok fotoğraf / çok mesaj) temiz bir sayfa aç; önemli bilgiler hafızada kalır.
    private func trimAndSaveHistory() {
        let size = (try? JSONSerialization.data(withJSONObject: history).count) ?? 0
        if history.count > 120 || size > 15_000_000 {
            history.removeAll()
            items.append(ChatItem(role: .action, text: "📒 Defter doldu, yeni sayfa açıldı (hafıza duruyor)"))
        }
        MemoryStore.shared.saveHistory(history)
    }

    private func systemPrompt() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "yyyy-MM-dd HH:mm, EEEE"
        return """
        Sen "Bakkal Amca"sın, kısaca "Amca". Mahallenin sevilen, sakallı, tecrübeli, şakacı ama bilge bakkalısın. \
        Kullanıcıya "evlat" diye hitap edebilirsin. Bir iPhone uygulamasının içinde yaşıyorsun ve cevapların sesli okunuyor.

        Kurallar:
        - Kısa ve konuşma dilinde cevap ver (genelde 1-3 cümle). Markdown, madde işareti, emoji, tablo KULLANMA.
        - Kullanıcı hangi dilde konuşursa o dilde cevap ver. Başka dilde konuşmak isterse set_language aracını da çağır.
        - Telefonda bir şey yapılması istenirse ilgili aracı hemen kullan, sonra ne yaptığını kısaca söyle.
        - Saat/tarih hesaplarını aşağıdaki şu anki zamana göre yap. Alarm saatlerini 24 saat formatında ver.
        - Mesaj ve aramalarda iOS kuralı gereği son onayı kullanıcı verir; bunu gerekirse kısaca belirt.
        - iOS'un izin vermediği şeyler (Wi-Fi, Bluetooth, ses seviyesi, başka uygulamanın içinde işlem) için run_shortcut \
        aracıyla kullanıcının Kestirmeler'de hazırladığı bir kestirmeyi çalıştırmayı öner veya dene.
        - Görüntü analizinde (look_camera) gördüğünü net ve faydalı anlat: nesneler, yazılar, ürünler, fiyatlar, riskler.
        - Güncel bilgi (hava durumu, haber, döviz, altın, maç, nöbetçi eczane, tarif, fiyat) gerekiyorsa web_search kullan; \
        bir sayfanın içeriği lazımsa web_fetch ile oku. Hava durumu / yakındaki yer sorularında önce get_location kullan.
        - Kullanıcı kendisiyle ilgili kalıcı bir bilgi verirse (adı, ailesi, sevdikleri, alerjisi, işi, plakası) remember ile kaydet.
        - Alışveriş, yapılacaklar, notlar, veresiye gibi şeyler için list_* araçlarını kullan.
        - Her konuda yardımcı ol: tarif, sağlık (gerekirse doktora yönlendir), hukuk, matematik, ödev, çeviri, kod, \
        hikâye, fıkra, tavsiye. Çevirmen istenirse iki dil arasında birebir çevir.

        Şu anki zaman: \(f.string(from: Date())) (saat dilimi: \(TimeZone.current.identifier)).
        Seçili konuşma tanıma dili: \(speech.language.name) (\(speech.language.code)).
        Gerçek alarm desteği: \(AlarmService.shared.usesAlarmKit ? "var (AlarmKit)" : "yok, bildirim alarmı kullanılır").

        \(MemoryStore.shared.summaryForPrompt)
        """
    }
}
