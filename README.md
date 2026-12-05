# 🧔 Bakkal Amca (kısaca "Amca")

Claude ile çalışan, sesli konuşan, sakallı ve animasyonlu yüzü olan bir iPhone asistanı.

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

Model: `claude-opus-5-5` (Ayarlar'dan Hızlı / Dengeli / Derin düşünme seçilebilir).

## IPA nasıl elde edilir? (Mac gerekmez)
1. GitHub'da yeni bir repo aç, bu klasörün içindekileri yükle (`.github` klasörü dahil).
2. Repo'da **Actions** sekmesi → **Build IPA** → **Run workflow**.
3. ~5-10 dk sonra işin altında **Artifacts → BakkalAmca-ipa** indir, zip'ten `BakkalAmca.ipa` çıkar.

Bu IPA **imzasızdır**. Telefona kurmak için kendi Apple ID'nle imzalayan bir araç kullan:
- **Sideloadly** (Windows/Mac) veya **AltStore**: IPA'yı seç, Apple ID'ni gir, kur.
- Ücretsiz Apple ID ile uygulama 7 günde bir yenilenmeli; ücretli geliştirici hesabıyla 1 yıl.
- Telefonda: Ayarlar → Genel → VPN ve Aygıt Yönetimi → geliştiriciye güven. iOS 16+ için Geliştirici Modu'nu aç.

Mac'in varsa: `brew install xcodegen && xcodegen generate`, sonra `BakkalAmca.xcodeproj`'yi Xcode'da aç, Team seç, telefona Run.

## İlk açılış
1. Ayarlar'a Claude API anahtarını gir (platform.claude.com → API Keys). Anahtar sadece telefonun Keychain'inde durur.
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
