import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var speech: SpeechManager
    @ObservedObject var llm = LocalLLM.shared

    @AppStorage("engine") private var engine = Engine.local.rawValue
    @AppStorage("internetAccess") private var internetAccess = true
    @AppStorage("effort") private var effort = "low"
    @AppStorage("handsFree") private var handsFree = true
    @AppStorage("gemini.tier") private var geminiTier = "fast"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Amca nerede düşünsün", selection: $engine) {
                        ForEach(Engine.allCases) { e in Text(e.title).tag(e.rawValue) }
                    }
                    NavigationLink {
                        ModelManagerView(llm: llm)
                    } label: {
                        HStack {
                            Text("Modeller")
                            Spacer()
                            Text(llm.isReady ? llm.selected.name : "İndirilmedi")
                                .foregroundStyle(llm.isReady ? Color.secondary : Color.red)
                        }
                    }
                } header: {
                    Text("Beyin")
                } footer: {
                    Text("\"Telefonda\" seçiliyken Amca indirdiğin modelle cihazında çalışır, API anahtarı gerekmez. Bulut seçenekleri isteğe bağlıdır ve anahtar ister.")
                }

                Section {
                    Toggle("İnternet kaynakları", isOn: $internetAccess)
                } header: {
                    Text("İnternet")
                } footer: {
                    Text(internetAccess
                         ? "Açık: Amca anahtarsız kaynaklardan bakar — web araması (DuckDuckGo), Wikipedia, hava durumu (Open-Meteo), döviz (Avrupa Merkez Bankası), sayfa okuma."
                         : "Kapalı: Amca internete hiç çıkmaz, sadece telefondaki bilgisiyle cevap verir.")
                }

                Section("Konuşma") {
                    Picker("Dil", selection: $speech.language) {
                        ForEach(Languages.all) { lang in
                            Text("\(lang.flag) \(lang.name)").tag(lang)
                        }
                    }
                    Toggle("Eller serbest (Amca konuşunca tekrar dinle)", isOn: $handsFree)
                }

                Section("Hafıza") {
                    Text("Amca'nın hatırladıkları: \(MemoryStore.shared.facts.count) bilgi, \(MemoryStore.shared.lists.count) liste")
                    Button("Hafızayı ve listeleri sil", role: .destructive) {
                        MemoryStore.shared.facts = []
                        MemoryStore.shared.lists = [:]
                    }
                }

                Section {
                    CloudKeyRow(provider: .gemini)
                    if engine == Engine.gemini.rawValue {
                        Picker("Gemini modeli", selection: $geminiTier) {
                            Text("Hızlı (Flash)").tag("fast")
                            Text("Akıllı (Pro)").tag("smart")
                        }
                    }
                    CloudKeyRow(provider: .claude)
                    if engine == Engine.claude.rawValue {
                        Picker("Düşünme", selection: $effort) {
                            Text("Hızlı").tag("low")
                            Text("Dengeli").tag("medium")
                            Text("Derin").tag("high")
                        }
                    }
                } header: {
                    Text("Bulut (isteğe bağlı)")
                } footer: {
                    Text("Gerek yok; istersen ekle. Gemini anahtarı varsa \"resim çiz\" de çalışır. Anahtarlar sadece bu telefonun Anahtar Zinciri'nde saklanır.")
                }

                Section("Bilgi") {
                    Text(AlarmService.shared.usesAlarmKit
                         ? "✅ Amca gerçek alarm kuruyor (AlarmKit)."
                         : "Alarmlar bildirim olarak kurulur.")
                    Text("iOS güvenlik kuralları nedeniyle mesaj gönderme ve arama son adımda senin onayınla olur. Wi-Fi, Bluetooth, ses gibi ayarlar için Kestirmeler'de kestirme hazırla, sonra Amca'ya \"… kestirmesini çalıştır\" de.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ayarlar")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") { dismiss() }
                }
            }
        }
    }
}

/// Bulut anahtarı: yapıştır → doğrula → kaydet.
struct CloudKeyRow: View {
    let provider: AIProvider
    init(provider: AIProvider) { self.provider = provider }
    @State private var key = ""
    @State private var status: String?
    @State private var checking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(provider.title).bold()
                Spacer()
                if provider.key != nil {
                    Label("Kayıtlı", systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(.green)
                }
            }
            HStack {
                SecureField(provider.keyPlaceholder, text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                PasteButton(payloadType: String.self) { strings in
                    if let s = strings.first { key = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
            }
            HStack {
                Button(checking ? "Kontrol ediliyor…" : "Kaydet") {
                    let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !k.isEmpty else { return }
                    checking = true
                    Task {
                        let problem = await provider.validate(k)
                        checking = false
                        if let problem {
                            status = problem
                        } else {
                            Keychain.set(k, for: provider.keyAccount)
                            key = ""
                            status = "✅ Kaydedildi"
                        }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(checking || key.isEmpty)
                if provider.key != nil {
                    Button("Sil", role: .destructive) {
                        Keychain.set("", for: provider.keyAccount)
                        status = "Silindi"
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
                Link("Anahtar al", destination: provider.keyURL).font(.caption)
            }
            if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
    }
}
