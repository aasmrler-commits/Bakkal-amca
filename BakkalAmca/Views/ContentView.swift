import SwiftUI

struct ContentView: View {
    @StateObject private var vm = ChatViewModel()
    @State private var typed = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                stage
                statusLine
                chatList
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
            .sheet(item: $vm.messageDraft) { draft in
                MessageComposeView(draft: draft) { _ in vm.messageDraft = nil }
                    .ignoresSafeArea()
            }
            .onAppear {
                if Keychain.get(Keychain.apiKeyAccount) == nil { vm.showSettings = true }
            }
        }
    }

    // MARK: - Sahne (Amca + kamera)

    private var stage: some View {
        HStack(spacing: 10) {
            AmcaFaceView(mood: vm.mood)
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

                Button { vm.micTapped() } label: {
                    Image(systemName: vm.speech.isListening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 82, height: 82)
                        .background(vm.speech.isListening ? Color.red : Color.green, in: Circle())
                        .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                        .scaleEffect(vm.speech.isListening ? 1.08 : 1)
                        .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: vm.speech.isListening)
                }
                .disabled(vm.isThinking)

                roundButton(icon: vm.speech.isSpeaking ? "speaker.slash.fill" : "camera.rotate",
                            title: vm.speech.isSpeaking ? "Sus" : "Kapat",
                            color: .gray) {
                    if vm.speech.isSpeaking { vm.speech.stopSpeaking() }
                    else if vm.showCamera { vm.toggleCamera() }
                }
                .opacity(vm.speech.isSpeaking || vm.showCamera ? 1 : 0.3)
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
