import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var speech: SpeechManager

    @State private var apiKey = Keychain.get(Keychain.apiKeyAccount) ?? ""
    @AppStorage("effort") private var effort = "low"
    @AppStorage("handsFree") private var handsFree = true
    @AppStorage("useAlarmShortcut") private var useAlarmShortcut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("sk-ant-...", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Link("Anahtar al: platform.claude.com", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                } header: {
                    Text("Claude API anahtarı")
                } footer: {
                    Text("Anahtar sadece bu telefonun Anahtar Zinciri'nde (Keychain) saklanır. Model: \(ClaudeClient.model)")
                }

                Section("Konuşma") {
                    Picker("Dil", selection: $speech.language) {
                        ForEach(Languages.all) { lang in
                            Text("\(lang.flag) \(lang.name)").tag(lang)
                        }
                    }
                    Toggle("Eller serbest (Amca konuşunca tekrar dinle)", isOn: $handsFree)
                    Picker("Düşünme", selection: $effort) {
                        Text("Hızlı").tag("low")
                        Text("Dengeli").tag("medium")
                        Text("Derin").tag("high")
                    }
                }

                Section {
                    Toggle("Alarmları Saat uygulamasına da kur", isOn: $useAlarmShortcut)
                } header: {
                    Text("Gerçek alarm (Kestirmeler)")
                } footer: {
                    Text("Kestirmeler uygulamasında \"Amca Alarm\" adında bir kestirme oluştur: Girdi olarak metin alsın, \"Alarm Oluştur\" eylemiyle saati Kestirme Girdisi'nden alsın. Böylece Amca telefon sessizdeyken bile çalan gerçek alarm kurar.")
                }

                Section("Bilgi") {
                    Text("iOS güvenlik kuralları nedeniyle mesaj gönderme ve arama son adımda senin onayınla olur. Wi-Fi, Bluetooth, ses gibi ayarlar için Kestirmeler'de kestirme hazırla, sonra Amca'ya \"… kestirmesini çalıştır\" de.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ayarlar")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Keychain.apiKeyAccount)
                        dismiss()
                    }
                }
            }
        }
    }
}
