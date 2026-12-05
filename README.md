# 🧔 Bakkal Amca (kısaca "Amca")

Tamamen **telefonunda çalışan** (API anahtarı yok), sesli konuşan, sakallı ve animasyonlu yüzü olan bir iPhone asistanı.

## Ollama mantığı
- **Ayarlar → Modeller**: Hugging Face'ten (mlx-community) model indir, seç, sil. İndirdikten sonra Amca internetsiz çalışır, konuşmalar telefondan çıkmaz.
- Önerilen: **Gemma 4 E2B** (Türkçesi iyi, fotoğraf görür). Hızlı: Qwen 3.5 2B. Büyük modeller 8 GB RAM'li iPhone ister.
- Listede olmayan bir MLX modelini adıyla (`mlx-community/...-4bit`) da indirebilirsin.
- **Ayarlar → İnternet kaynakları** (aç/kapa): anahtarsız kaynaklar — DuckDuckGo araması, Wikipedia, Open-Meteo hava durumu, Avrupa Merkez Bankası döviz kuru, web sayfası okuma.
- İstersen bulut motoru da seçebilirsin (Gemini / Claude, anahtar ister). Gemini anahtarı varsa "resim çiz" de çalışır.

## Neler yapabilir?
| Komut örneği | Ne olur |
|---|---|
| "Amca yarın 7'de uyandır" | Alarm kurar (bildirim alarmı; istersen Saat uygulamasına da) |
| "10 dakikalık zamanlayıcı kur" | Geri sayım |
| "Anneme 'geliyorum' diye mesaj at" | Rehberden bulur, mesajı hazırlar → sen **Gönder**'e basarsın |
| "Ahmet'e WhatsApp'tan yaz…" | WhatsApp'ı mesaj hazır şekilde açar |
| "Babamı ara" | Arama başlatır |
| "Feneri aç", "Parlaklığı %30 yap", "Pil kaç?" | Telefonu kontrol eder |
| "Yarın 15:00'te dişçi randevusunu takvime ekle" | Takvim / anımsatıcı |
| "Bak bakalım bu ne?", "Şu yazıyı oku" | Kameradan fotoğraf çekip analiz eder |
| "Let's talk in English" / "Almanca konuşalım" | Dil değiştirir (13 dil) |
| "İstanbul'da hava nasıl?" | Web'de arar |
| "Wi-Fi kapat kestirmesini çalıştır" | Kestirmeler (Shortcuts) üzerinden her şey |

Ayrıca: kalıcı hafıza (adını, sevdiklerini hatırlar), alışveriş/yapılacak/not/veresiye listeleri, konum ve yol tarifi
(Apple/Google Maps/Waze), müzik çalma, galeriden fotoğraf analizi, panoya kopyala/oku, paylaş, cihaz durumu,
web'de arama ve sayfa okuma, hızlı komut düğmeleri, sohbetin kaydedilmesi. iOS 26'da AlarmKit ile **gerçek alarm**.

## IPA
Her `main` push'unda GitHub Actions IPA'yı derler ve **Releases → latest** altına koyar:
`https://github.com/aasmrler-commits/Bakkal-amca/releases/download/latest/BakkalAmca.ipa`

### Kurulum (ESign / Sideloadly)
IPA **imzasız** gelir; ESign kendi sertifikanla imzalar. Eski sürüm kuruluysa önce sil.
iOS 16+: Ayarlar → Gizlilik ve Güvenlik → **Geliştirici Modu** açık olmalı.

## İlk açılış
1. Açılış ekranında bir model indir (Wi-Fi önerilir, bir kere iner).
2. Mikrofon, konuşma tanıma, bildirim, kamera, rehber izinlerini ver.
3. Yeşil mikrofona bas, konuş. "Eller serbest" açıksa Amca cevap verince seni tekrar dinler.

## Gerçek "Saat" alarmı (isteğe bağlı)
iOS, uygulamaların Saat uygulamasına doğrudan alarm yazmasına izin vermez. Çözüm:
Kestirmeler → yeni kestirme, adı **Amca Alarm** → eylem: **Alarm Oluştur**, saat = *Kestirme Girdisi*.
Sonra Amca Ayarlar'ında "Alarmları Saat uygulamasına da kur"u aç.

## iOS'un sınırları (dürüst not)
Apple hiçbir uygulamaya telefonu "tamamen" kontrol etme izni vermez:
- SMS/WhatsApp mesajı ve aramada son **Gönder/Ara** onayı sende.
- Wi-Fi, Bluetooth, ses seviyesi, başka uygulamaların içi doğrudan kontrol edilemez → bunlar için Kestirmeler'de kestirme yapıp Amca'ya çalıştırt.
- Uygulama kapalıyken "Hey Amca" ile uyanmaz; açıp mikrofona basman gerekir (Siri'ye "Amca'yı aç" diyebilirsin).

## Dosyalar
- `BakkalAmca/Core/ClaudeClient.swift` – Claude API bağlantısı
- `BakkalAmca/Core/ChatViewModel.swift` – sohbet + araç döngüsü, Amca'nın kişiliği (system prompt)
- `BakkalAmca/Core/AmcaTools.swift` – Claude'a tanıtılan telefon komutları
- `BakkalAmca/Core/PhoneController.swift` – komutların telefonda uygulanması
- `BakkalAmca/Core/SpeechManager.swift` – ses tanıma ve konuşma
- `BakkalAmca/Core/CameraManager.swift` – kamera
- `BakkalAmca/Views/AmcaFaceView.swift` – sakallı, göz kırpan, konuşan yüz
