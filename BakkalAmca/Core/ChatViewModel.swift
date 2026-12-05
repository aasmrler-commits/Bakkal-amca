import Foundation
import SwiftUI
import Combine

enum AmcaMood {
    case idle, listening, thinking, speaking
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
        return .idle
    }

    var handsFree: Bool { UserDefaults.standard.bool(forKey: "handsFree") }
    var effort: String { UserDefaults.standard.string(forKey: "effort") ?? "low" }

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
            return await self.camera.capture(front: front)
        }

        items.append(ChatItem(role: .amca, text: "Hoş geldin evlat! Ben Bakkal Amca. Mikrofona bas, konuş; alarm kurarım, mesaj yazarım, kameradan bakarım. Ne lazım?"))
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
        items = [ChatItem(role: .amca, text: "Defteri temize çektim evlat. Buyur, ne lazım?")]
    }

    private func maybeAutoListen() {
        guard handsFree, lastInputWasVoice, !isThinking, !speech.isSpeaking, !speech.isListening else { return }
        Task { try? await speech.startListening() }
    }

    // MARK: - Claude döngüsü

    func send(_ text: String, image: UIImage? = nil) async {
        guard let key = Keychain.get(Keychain.apiKeyAccount), !key.isEmpty else {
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
        - Güncel bilgi (hava durumu, haber, döviz, maç) gerekiyorsa web_search kullan.

        Şu anki zaman: \(f.string(from: Date())) (saat dilimi: \(TimeZone.current.identifier)).
        Seçili konuşma tanıma dili: \(speech.language.name) (\(speech.language.code)).
        """
    }
}
