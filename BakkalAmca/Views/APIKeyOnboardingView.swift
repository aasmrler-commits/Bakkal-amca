import SwiftUI

/// İlk açılışta Claude API anahtarını isteyen ekran (yapıştır → doğrula → kaydet).
struct APIKeyOnboardingView: View {
    var onDone: () -> Void

    @State private var key = ""
    @State private var checking = false
    @State private var errorText: String?
    @State private var showKey = false

    private var trimmed: String {
        key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                AmcaFaceView(mood: checking ? .thinking : (errorText == nil ? .idle : .listening))
                    .frame(height: 220)
                    .padding(.top, 24)

                Text("Hoş geldin evlat!")
                    .font(.largeTitle.bold())
                Text("Seninle konuşabilmem için Claude API anahtarına ihtiyacım var. Bir kere yapıştırman yeter, sadece bu telefonda saklarım.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)

                VStack(spacing: 10) {
                    HStack {
                        Group {
                            if showKey {
                                TextField("sk-ant-...", text: $key)
                            } else {
                                SecureField("sk-ant-...", text: $key)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                        .onSubmit(save)

                        Button { showKey.toggle() } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye")
                        }
                        .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .stroke(errorText == nil ? Color.black.opacity(0.1) : Color.red, lineWidth: 1))

                    // Sistem yapıştır düğmesi: izin sorusu çıkarmadan panodakini alır
                    PasteButton(payloadType: String.self) { strings in
                        guard let first = strings.first else { return }
                        Task { @MainActor in
                            key = first.trimmingCharacters(in: .whitespacesAndNewlines)
                            errorText = nil
                            if key.hasPrefix("sk-ant-") { save() }
                        }
                    }
                    .buttonBorderShape(.capsule)
                    .labelStyle(.titleAndIcon)
                }
                .padding(.horizontal)

                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }

                Button(action: save) {
                    HStack {
                        if checking { ProgressView().tint(.white) }
                        Text(checking ? "Kontrol ediliyor…" : "Kaydet ve başla")
                            .bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(trimmed.isEmpty ? Color.gray : Color.green, in: RoundedRectangle(cornerRadius: 16))
                    .foregroundStyle(.white)
                }
                .disabled(trimmed.isEmpty || checking)
                .padding(.horizontal)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Anahtarı nereden alırım?").font(.subheadline.bold())
                    Text("1. platform.claude.com adresine gir ve hesap aç / giriş yap.\n2. Settings → API Keys → Create Key.\n3. Çıkan sk-ant-… ile başlayan anahtarı kopyala, buraya yapıştır.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Link("platform.claude.com'u aç", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                        .font(.footnote.bold())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal)

                Button("Şimdilik geç") { onDone() }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 30)
            }
        }
        .background(
            LinearGradient(colors: [Color(red: 0.99, green: 0.95, blue: 0.86), Color(red: 0.93, green: 0.86, blue: 0.74)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .interactiveDismissDisabled()
    }

    private func save() {
        let k = trimmed
        guard !k.isEmpty, !checking else { return }
        guard k.hasPrefix("sk-ant-") else {
            errorText = "Anahtar \"sk-ant-\" ile başlamalı. Doğru şeyi kopyaladığından emin ol."
            return
        }
        checking = true
        errorText = nil
        Task { @MainActor in
            let problem = await ClaudeClient.validate(key: k)
            checking = false
            if let problem {
                errorText = problem
            } else {
                Keychain.set(k, for: Keychain.apiKeyAccount)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onDone()
            }
        }
    }
}
