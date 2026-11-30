import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var mixer = Mixer()
    @State private var scegli = false
    @State private var progresso: Double?
    @State private var tracce: [Stem: URL] = [:]
    @State private var titolo = "Nessun brano"
    @State private var errore: String?
    @State private var modalita: Modalita = .quattro

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(titolo).font(.headline).lineLimit(2).multilineTextAlignment(.center)

                if let p = progresso {
                    ProgressView(value: p) { Text("Separazione in corso… \(Int(p * 100))%") }
                }

                if !tracce.isEmpty {
                    ForEach(Stem.allCases.filter { tracce[$0] != nil }) { s in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(s.nome).font(.subheadline.bold())
                                Spacer()
                                Button(mixer.muti.contains(s) ? "Muto" : "Attivo") {
                                    if mixer.muti.contains(s) { mixer.muti.remove(s) } else { mixer.muti.insert(s) }
                                    mixer.aggiornaVolumi()
                                }
                                .buttonStyle(.bordered)
                                .tint(mixer.muti.contains(s) ? .red : .green)
                            }
                            Slider(value: Binding(get: { Double(mixer.volumi[s] ?? 1) },
                                                  set: { mixer.volumi[s] = Float($0); mixer.aggiornaVolumi() }),
                                   in: 0...1)
                        }
                        .padding(10)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }

                    Button(mixer.inRiproduzione ? "Stop" : "Play") { mixer.playPausa() }
                        .buttonStyle(.borderedProminent).controlSize(.large)

                    ShareLink(items: Stem.allCases.compactMap { tracce[$0] }) {
                        Label("Esporta le tracce (WAV)", systemImage: "square.and.arrow.up")
                    }
                }

                Spacer()

                Picker("Modalità", selection: $modalita) {
                    ForEach(Modalita.allCases) { Text($0.nome).tag($0) }
                }
                .pickerStyle(.menu)
                .disabled(progresso != nil)

                Button { scegli = true } label: {
                    Label("Scegli un brano", systemImage: "music.note")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(progresso != nil)

                Text("Versione di prova 0.5 – Demucs 4/6 tracce")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("ARNOSTEMS")
            .fileImporter(isPresented: $scegli, allowedContentTypes: [.audio]) { r in
                if case .success(let url) = r { Task { await separa(url) } }
            }
            .alert("Errore", isPresented: Binding(get: { errore != nil }, set: { if !$0 { errore = nil } })) {
                Button("OK") {}
            } message: { Text(errore ?? "") }
        }
    }

    private func separa(_ url: URL) async {
        let accesso = url.startAccessingSecurityScopedResource()
        defer { if accesso { url.stopAccessingSecurityScopedResource() } }
        mixer.ferma()
        tracce = [:]
        titolo = url.deletingPathExtension().lastPathComponent
        progresso = 0
        let m = modalita
        do {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let cartella = docs.appendingPathComponent(titolo)
            let r = try await Task.detached(priority: .userInitiated) {
                try await Separator(modalita: m).separa(url: url, cartella: cartella) { p in
                    Task { @MainActor in progresso = p }
                }
            }.value
            tracce = r
            try mixer.carica(r)
        } catch {
            errore = error.localizedDescription
        }
        progresso = nil
    }
}
