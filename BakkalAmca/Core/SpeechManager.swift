import Foundation
import AVFoundation
import Speech
import NaturalLanguage

/// Mikrofon -> yazı (Speech) ve yazı -> ses (AVSpeechSynthesizer).
@MainActor
final class SpeechManager: NSObject, ObservableObject {
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var transcript = ""
    @Published var language: AmcaLanguage {
        didSet { UserDefaults.standard.set(language.code, forKey: "language") }
    }

    var onFinalTranscript: ((String) -> Void)?
    var onFinishedSpeaking: (() -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?
    private var pendingUtterances = 0

    override init() {
        let saved = UserDefaults.standard.string(forKey: "language")
        language = saved.flatMap { Languages.find($0) } ?? Languages.defaultLanguage
        super.init()
        synthesizer.delegate = self
        configureAudioSession()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default,
                                 options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
        try? session.setActive(true)
    }

    // MARK: - Dinleme

    func requestPermissions() async -> Bool {
        let speechOK = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        let micOK = await AVAudioApplication.requestRecordPermission()
        return speechOK && micOK
    }

    func startListening() async throws {
        guard !isListening else { return }
        stopSpeaking()
        guard await requestPermissions() else {
            throw ClaudeError(message: "Mikrofon / konuşma tanıma izni verilmedi. Ayarlar > Amca'dan aç.")
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language.code)), recognizer.isAvailable else {
            throw ClaudeError(message: "\(language.name) için konuşma tanıma şu an kullanılamıyor.")
        }

        configureAudioSession()
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        request = req

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
        audioEngine.prepare()
        try audioEngine.start()

        transcript = ""
        isListening = true
        restartSilenceTimer(seconds: 6) // hiç konuşmazsa 6 sn sonra kapan

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            guard let self else { return }
            Task { @MainActor in
                guard self.isListening else { return }
                if let text { self.transcript = text; self.restartSilenceTimer(seconds: 1.6) }
                if isFinal || failed { self.finishListening() }
            }
        }
    }

    private func restartSilenceTimer(seconds: TimeInterval) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.finishListening() }
        }
    }

    /// Dinlemeyi bitirir ve metni gönderir.
    func finishListening() {
        guard isListening else { return }
        isListening = false
        silenceTimer?.invalidate()
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { onFinalTranscript?(text) }
    }

    /// GönderMEden iptal eder.
    func cancelListening() {
        transcript = ""
        finishListening()
    }

    // MARK: - Konuşma

    func speak(_ raw: String) {
        let text = raw
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "`", with: "")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice(for: text)
        utterance.rate = 0.5
        utterance.pitchMultiplier = 0.85 // biraz kalın, amca sesi
        pendingUtterances += 1
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        pendingUtterances = 0
        isSpeaking = false
    }

    /// Cevabın dilini algılayıp o dile uygun (mümkünse erkek, kaliteli) ses seçer.
    private func voice(for text: String) -> AVSpeechSynthesisVoice? {
        var langPrefix = String(language.code.prefix(2))
        if let detected = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue {
            langPrefix = String(detected.prefix(2))
        }
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(langPrefix) }
        let ranked = voices.sorted { a, b in
            func score(_ v: AVSpeechSynthesisVoice) -> Int {
                var s = 0
                if v.gender == .male { s += 10 }
                if v.quality == .premium { s += 5 } else if v.quality == .enhanced { s += 3 }
                if v.language == language.code { s += 1 }
                return s
            }
            return score(a) > score(b)
        }
        return ranked.first ?? AVSpeechSynthesisVoice(language: language.code)
    }
}

extension SpeechManager: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded(cancelled: true) }
    }

    private func utteranceEnded(cancelled: Bool = false) {
        pendingUtterances = max(0, pendingUtterances - 1)
        if pendingUtterances == 0 && isSpeaking {
            isSpeaking = false
            if !cancelled { onFinishedSpeaking?() }
        }
    }
}
