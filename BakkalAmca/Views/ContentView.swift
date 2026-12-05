import SwiftUI
import PhotosUI

struct ContentView: View {
    @StateObject private var vm = ChatViewModel()
    @State private var typed = ""
    @FocusState private var typing: Bool
    @State private var photoItem: PhotosPickerItem?
    @State private var needsSetup = !Engine.current.isReady

    private let quickActions: [QuickAction] = [
        .init(title: "☀️ Hava", prompt: "Bugün burada hava nasıl?"),
        .init(title: "🛒 Listem", prompt: "Alışveriş listemi oku"),
        .init(title: "⏰ Alarmlar", prompt: "Kurulu alarmlarım neler?"),
        .init(title: "📰 Haberler", prompt: "Bugünün önemli haberlerini kısaca anlat"),
        .init(title: "💱 Döviz", prompt: "Dolar, euro ve gram altın şu an ne kadar?"),
        .init(title: "🗣️ Çevirmen", prompt: "Çevirmen modunu aç: ben Türkçe konuşacağım, sen İngilizceye çevir"),
        .init(title: "😂 Fıkra", prompt: "Bir bakkal fıkrası anlat")
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                stage
                statusLine
                chatList
                quickBar
                controls
            }
            .background(
                LinearGradient(colors: [Color(red: 0.99, green: 0.95, blue: 0.86), Color(red: 0.93, green: 0.86, blue: 0.74)],
                               startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            )
            .navigationTitle("Bakkal Amca")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .sheet(isPresented: $vm.showSettings) { SettingsView(speech: vm.speech) }
            .sheet(item: $vm.shareText) { item in ShareSheet(items: [item.text]) }
            .onChange(of: photoItem) {
                guard let item = photoItem else { return }
                photoItem = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        vm.analyzePhoto(img)
                    }
                }
            }
            .sheet(item: $vm.messageDraft) { draft in
                MessageComposeView(draft: draft) { _ in vm.messageDraft = nil }
                    .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $needsSetup) {
                ModelSetupView { needsSetup = false }
            }
        }
    }

    // MARK: - Sahne (Amca + kamera)

    private var stage: some View {
        HStack(spacing: 10) {
            AmcaFaceView(mood: vm.mood, glasses: vm.isLooking)
                .frame(maxWidth: vm.showCamera ? 150 : .infinity)
                .background(
                    Circle()
                        .fill(glowColor.opacity(0.25))
                        .blur(radius: 30)
                        .scaleEffect(vm.mood == .listening ? 1.1 : 0.9)
                        .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: vm.mood == .listening)
                )
            if vm.showCamera {
                ZStack(alignment: .topTrailing) {
                    CameraPreview(session: vm.camera.session)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    Button { vm.camera.flip() } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .padding(8)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .padding(8)
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(height: 270)
        .padding(.horizontal)
        .padding(.top, 8)
        .animation(.spring(duration: 0.35), value: vm.showCamera)
    }

    private var glowColor: Color {
        switch vm.mood {
        case .listening: return .green
        case .thinking: return .orange
        case .speaking: return .blue
        case .idle: return .brown
        case .happy: return .yellow
        }
    }

    private var statusLine: some View {
        Group {
            switch vm.mood {
            case .listening:
                Text(vm.speech.transcript.isEmpty ? "Dinliyorum evlat…" : vm.speech.transcript)
            case .thinking: Text("Amca düşünüyor…")
            case .speaking: Text("Amca konuşuyor…")
            case .idle: Text("\(vm.speech.language.flag) Mikrofona bas ve konuş")
            case .happy: Text("Hallettim evlat 👍")
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    // MARK: - Sohbet

    private var chatList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(vm.items) { item in
                        bubble(item).id(item.id)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
            }
            .onChange(of: vm.items.count) {
                if let last = vm.items.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    @ViewBuilder
    private func bubble(_ item: ChatItem) -> some View {
        switch item.role {
        case .action:
            Text(item.text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Color.black.opacity(0.06), in: Capsule())
                .frame(maxWidth: .infinity)
        case .error:
            Label(item.text, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .user, .amca:
            let isUser = item.role == .user
            HStack {
                if isUser { Spacer(minLength: 40) }
                VStack(alignment: .leading, spacing: 6) {
                    if let img = item.image {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 160, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    Text(item.text)
                        .textSelection(.enabled)
                }
                .padding(10)
                .background(isUser ? Color.accentColor.opacity(0.9) : Color.white,
                            in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(isUser ? Color.white : Color.primary)
                if !isUser { Spacer(minLength: 40) }
            }
        }
    }

    // MARK: - Hızlı komutlar

    private var quickBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(quickActions) { action in
                    Button(action.title) { vm.sendTyped(action.prompt) }
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.white.opacity(0.85), in: Capsule())
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 6)
        .disabled(vm.isThinking)
    }

    // MARK: - Kontroller

    private var controls: some View {
        VStack(spacing: 10) {
            HStack {
                TextField("Amca'ya yaz…", text: $typed, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($typing)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
                    .onSubmit(sendTyped)
                Button(action: sendTyped) {
                    Image(systemName: "paperplane.fill")
                        .font(.title3)
                }
                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty || vm.isThinking)
            }

            HStack(spacing: 28) {
                roundButton(icon: vm.showCamera ? "eye.fill" : "camera.fill",
                            title: vm.showCamera ? "Bak Amca" : "Kamera",
                            color: .orange) { vm.lookTapped() }

                Button { vm.isThinking ? vm.stop() : vm.micTapped() } label: {
                    Image(systemName: vm.isThinking ? "stop.circle.fill" : (vm.speech.isListening ? "stop.fill" : "mic.fill"))
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 82, height: 82)
                        .background(vm.isThinking || vm.speech.isListening ? Color.red : Color.green, in: Circle())
                        .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                        .scaleEffect(vm.speech.isListening ? 1.08 : 1)
                        .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: vm.speech.isListening)
                }

                if vm.speech.isSpeaking || vm.showCamera {
                    roundButton(icon: vm.speech.isSpeaking ? "speaker.slash.fill" : "xmark",
                                title: vm.speech.isSpeaking ? "Sus" : "Kapat",
                                color: .gray) {
                        if vm.speech.isSpeaking { vm.speech.stopSpeaking() }
                        else { vm.toggleCamera() }
                    }
                } else {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        VStack(spacing: 4) {
                            Image(systemName: "photo.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 54, height: 54)
                                .background(Color.purple, in: Circle())
                            Text("Galeri").font(.caption2).foregroundStyle(.primary)
                        }
                    }
                    .disabled(vm.isThinking)
                }
            }
        }
        .padding()
        .background(.ultraThinMaterial)
    }

    private func roundButton(icon: String, title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(color, in: Circle())
                Text(title).font(.caption2).foregroundStyle(.primary)
            }
        }
    }

    private func sendTyped() {
        let text = typed
        typed = ""
        typing = false
        vm.sendTyped(text)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                ForEach(Languages.all) { lang in
                    Button("\(lang.flag) \(lang.name)") { vm.speech.language = lang }
                }
            } label: {
                Text(vm.speech.language.flag).font(.title3)
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { vm.newChat() } label: { Image(systemName: "square.and.pencil") }
            Button { vm.showSettings = true } label: { Image(systemName: "gearshape.fill") }
        }
    }
}

struct QuickAction: Identifiable {
    let title: String
    let prompt: String
    var id: String { title }
}
