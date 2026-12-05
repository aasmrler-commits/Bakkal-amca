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

Ayrıca: kalıcı hafıza (adını, sevdiklerini hatırlar), alışveriş/yapılacak/not/veresiye listeleri, konum ve yol tarifi
(Apple/Google Maps/Waze), müzik çalma, galeriden fotoğraf analizi, panoya kopyala/oku, paylaş, cihaz durumu,
web'de arama ve sayfa okuma, hızlı komut düğmeleri, sohbetin kaydedilmesi. iOS 26'da AlarmKit ile **gerçek alarm**.

Model: `claude-opus-5-5` (Ayarlar'dan Hızlı / Dengeli / Derin düşünme seçilebilir).

## IPA
Her `main` push'unda GitHub Actions IPA'yı derler ve **Releases → latest** altına koyar:
`https://github.com/aasmrler-commits/Bakkal-amca/releases/download/latest/BakkalAmca.ipa`

### API anahtarını uygulamaya gömmek (bir kez)
Repo → **Settings → Secrets and variables → Actions → New repository secret**
- Name: `ANTHROPIC_API_KEY`  Value: `sk-ant-...` (platform.claude.com → API Keys)

Sonra Actions → Build IPA → Run workflow. Yeni IPA'da anahtar hazır gelir.
⚠️ Anahtar gömülü IPA'yı kimseyle paylaşma ve repoyu herkese açık yapma: IPA'dan anahtar çıkarılabilir.

### ESign ile kurulum
IPA ad-hoc imzalı gelir, ESign kendi sertifikanla yeniden imzalar.
"Uygulama bütünlüğü doğrulanamadı / integrity could not be verified" hatası alırsan:
1. ESign → Sertifikalar: sertifikan **Revoked / İptal edildi** görünüyorsa sorun IPA'da değil sertifikada. Paylaşılan/ücretsiz sertifikalar Apple tarafından sık iptal edilir; geçerli bir sertifika gerekir.
2. Geliştirici (development) sertifikasıysa telefonunun **UDID**'i profilde kayıtlı olmalı.
3. iOS 16+: Ayarlar → Gizlilik ve Güvenlik → **Geliştirici Modu** açık olmalı.
4. ESign imzalarken "Bundle ID değiştir"i kapatıp/açıp tekrar dene, eski kurulu sürümü silip yeniden kur.

### IPA'yı GitHub'da kendi sertifikanla imzalatmak (önerilen)
Şu secret'ları ekle; derleme IPA'yı doğrudan senin sertifikanla imzalar:
- `P12_BASE64`: `.p12` dosyasının base64 hali (Mac/Linux: `base64 -i cert.p12 | pbcopy`, Windows: `certutil -encode cert.p12 out.txt`, başlık/son satırları sil)
- `P12_PASSWORD`: p12 şifresi
- `PROVISION_BASE64`: `.mobileprovision` dosyasının base64 hali

Derleme loglarında profil adı, bitiş tarihi ve bundle ID yazar.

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
