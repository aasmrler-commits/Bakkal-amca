import SwiftUI

/// Ollama mantığı: modelleri internetten indir, seç, sil. İndirdikten sonra internetsiz çalışır.
struct ModelManagerView: View {
    @ObservedObject var llm: LocalLLM
    @State private var customID = ""
    @State private var confirmDelete: LocalModelInfo?

    init(llm: LocalLLM = .shared) { self.llm = llm }

    private var models: [LocalModelInfo] {
        var list = LocalCatalog.all
        for id in llm.downloadedIDs where !list.contains(where: { $0.id == id }) {
            list.append(LocalCatalog.info(id))
        }
        return list
    }

    var body: some View {
        List {
            Section {
                ForEach(models) { m in
                    ModelRow(model: m, llm: llm, onDelete: { confirmDelete = m })
                }
            } header: {
                Text("Modeller")
            } footer: {
                Text("Model bir kere indirilir, sonra Amca tamamen telefonunda çalışır; konuşmaların hiçbir sunucuya gitmez. İndirmeyi Wi-Fi'da yap. 3B üstü modeller yeni iPhone (8 GB RAM) ister.")
            }

            Section {
                TextField("mlx-community/model-adı-4bit", text: $customID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("İndir ve kullan") {
                    let id = customID.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard id.contains("/") else { return }
                    customID = ""
                    llm.selectedID = id
                    Task { try? await llm.load(id) }
                }
                .disabled(!customID.contains("/") || llm.busyID != nil)
            } header: {
                Text("Hugging Face'ten başka model")
            } footer: {
                Text("huggingface.co/mlx-community içindeki MLX biçimli (4bit önerilir) sohbet modellerinin adını yaz.")
            }

            if let err = llm.lastError {
                Section { Text(err).foregroundStyle(.red).font(.footnote) }
            }
        }
        .navigationTitle("Modeller")
        .task {
            for m in models { await llm.fetchSize(m.id) }
        }
        .alert("Model silinsin mi?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Sil", role: .destructive) {
                if let m = confirmDelete { llm.delete(m.id) }
                confirmDelete = nil
            }
            Button("Vazgeç", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("\(confirmDelete?.name ?? "") telefondan silinir. İstersen sonra yeniden indirirsin.")
        }
    }
}

struct ModelRow: View {
    let model: LocalModelInfo
    @ObservedObject var llm: LocalLLM
    var onDelete: () -> Void

    private var downloaded: Bool { llm.downloadedIDs.contains(model.id) }
    private var selected: Bool { llm.selectedID == model.id }
    private var busy: Bool { llm.busyID == model.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(model.name).font(.headline)
                        if model.vision { Image(systemName: "eye").font(.caption).foregroundStyle(.blue) }
                    }
                    Text(model.note).font(.caption).foregroundStyle(.secondary)
                    if let size = llm.sizes[model.id] {
                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if llm.crashedIDs.contains(model.id) {
                        Text("⚠️ Bu telefonun belleğine sığmadı").font(.caption2).foregroundStyle(.red)
                    } else if llm.fits(model.id) == false {
                        Text("⚠️ Bu telefon için büyük").font(.caption2).foregroundStyle(.orange)
                    }
                }
                Spacer()
                if busy {
                    ProgressView()
                } else if downloaded {
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                } else {
                    Button {
                        llm.selectedID = model.id
                        Task { try? await llm.load(model.id) }
                    } label: {
                        Label("İndir", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(llm.busyID != nil)
                }
            }
            if busy, let p = llm.progress[model.id] {
                ProgressView(value: p) {
                    Text(p < 1 ? "İndiriliyor %\(Int(p * 100))" : "Belleğe yükleniyor…").font(.caption)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if downloaded && !busy && !llm.crashedIDs.contains(model.id) { llm.selectedID = model.id }
        }
    }
}

/// İlk açılış: anahtar yerine bir model indirt.
struct ModelSetupView: View {
    var onDone: () -> Void
    @ObservedObject var llm = LocalLLM.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    AmcaFaceView(mood: llm.busyID != nil ? .thinking : .idle)
                        .frame(height: 180)
                    Text("Hoş geldin evlat!").font(.title.bold())
                    Text("Bana bir beyin indir, sonra tamamen bu telefonda, anahtarsız ve internetsiz çalışırım. Önerdiğimi seç, bir kere iner.")
                        .multilineTextAlignment(.center)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }
                .padding(.vertical, 8)
                ModelManagerView(llm: llm)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Başla") { onDone() }
                        .bold()
                        .disabled(!llm.isReady)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Sonra") { onDone() }
                }
            }
            .onChange(of: llm.downloadedIDs) {
                if llm.isReady && llm.busyID == nil { onDone() }
            }
        }
    }
}
