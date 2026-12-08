import SwiftUI
import UniformTypeIdentifiers

extension Stem {
    var colore: Color {
        switch self {
        case .voce: Color(red: 1.0, green: 0.42, blue: 0.42)
        case .batteria: Color(red: 1.0, green: 0.66, blue: 0.30)
        case .basso: Color(red: 0.30, green: 0.67, blue: 0.97)
        case .chitarra: Color(red: 0.41, green: 0.86, blue: 0.49)
        case .piano: Color(red: 0.69, green: 0.59, blue: 0.99)
        case .altro: Color(red: 0.68, green: 0.71, blue: 0.74)
        }
    }
}

private let fondo = Color(red: 0.067, green: 0.071, blue: 0.078)
private let scheda = Color(red: 0.102, green: 0.106, blue: 0.118)
private let bordo = Color(red: 0.173, green: 0.180, blue: 0.200)
private let tasto = Color(red: 0.149, green: 0.157, blue: 0.173)
private let testo2 = Color(red: 0.66, green: 0.67, blue: 0.70)

struct ContentView: View {
    @StateObject private var mixer = Mixer()
    @State private var scegli = false
    @State private var progresso: Double?
    @State private var tracce: [Stem: URL] = [:]
    @State private var titolo = "Nessun brano"
    @State private var errore: String?
    @State private var modalita: Modalita = .quattro
    @State private var trascina: Double?
    @State private var info = false
    @State private var sceltaEsporta = false
    @State private var daCondividere: [Any] = []
    @State private var mostraCondividi = false

    var body: some View {
        ZStack {
            fondo.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("ARNOSTEMS").font(.system(size: 28, weight: .bold))
                    Spacer()
                    Button { info = true } label: {
                        Image(systemName: "info.circle").font(.system(size: 20))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Informazioni")
                    if !tracce.isEmpty {
                        Button { mixer.ferma(); tracce = [:]; titolo = "Nessun brano" } label: {
                            Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .background(scheda, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(bordo))
                        }
                        .accessibilityLabel("Nuovo brano")
                        .disabled(progresso != nil)
                    }
                }
                Text(sottotitolo).font(.system(size: 15)).foregroundStyle(testo2).lineLimit(1)

                if let p = progresso {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Separazione in corso").font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Text("\(Int(p * 100))%").foregroundStyle(testo2)
                        }
                        ProgressView(value: p).tint(Stem.basso.colore)
                    }
                    .padding(14)
                    .background(scheda, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(bordo))
                }

                if tracce.isEmpty {
                    Spacer()
                    if progresso == nil { sceltaModalita }
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(Stem.allCases.filter { tracce[$0] != nil }) { s in rigaTraccia(s) }
                        }
                    }
                    trasporto
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .foregroundStyle(Color(white: 0.95))
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $info) { InfoView() }
        .sheet(isPresented: $mostraCondividi) { FoglioCondividi(elementi: daCondividere) }
        .confirmationDialog("Esporta le tracce", isPresented: $sceltaEsporta, titleVisibility: .visible) {
            Button("Cartella \"\(titolo)\"") { esporta(zip: false) }
            Button("File ZIP") { esporta(zip: true) }
            Button("File singoli") {
                daCondividere = Stem.allCases.compactMap { tracce[$0] }
                mostraCondividi = true
            }
            Button("Annulla", role: .cancel) {}
        }
        .fileImporter(isPresented: $scegli, allowedContentTypes: [.audio]) { r in
            if case .success(let url) = r { Task { await separa(url) } }
        }
        .alert("Errore", isPresented: Binding(get: { errore != nil }, set: { if !$0 { errore = nil } })) {
            Button("OK") {}
        } message: { Text(errore ?? "") }
    }

    private var sottotitolo: String {
        if tracce.isEmpty { return titolo == "Nessun brano" ? "Scegli un brano da separare" : titolo }
        return "\(titolo) · \(tracce.count) tracce · \(tempo(mixer.durata))"
    }

    private var sceltaModalita: some View {
        VStack(spacing: 10) {
            ForEach(Modalita.allCases) { m in
                Button { modalita = m } label: {
                    HStack {
                        Text(m.nome).font(.system(size: 16, weight: .semibold))
                        Spacer()
                        if modalita == m { Image(systemName: "checkmark.circle.fill").foregroundStyle(Stem.basso.colore) }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(modalita == m ? Stem.basso.colore.opacity(0.15) : scheda, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(modalita == m ? Stem.basso.colore : bordo, lineWidth: modalita == m ? 2 : 1))
                }
                .buttonStyle(.plain)
            }
            Button { scegli = true } label: {
                Label("Scegli un brano", systemImage: "music.note")
                    .font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Color(white: 0.95), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(fondo)
            }
            .buttonStyle(.plain)
            Text("Versione 1.3 – esporta cartella o ZIP").font(.caption2).foregroundStyle(testo2)
        }
    }

    private func rigaTraccia(_ s: Stem) -> some View {
        let attiva = mixer.attiva(s)
        let vol = mixer.volumi[s] ?? 1
        return HStack(spacing: 8) {
            Animazione(nome: s.animazione, fasci: s.fasci, suona: mixer.inRiproduzione, attiva: attiva)
                .frame(width: 112, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Circle().fill(s.colore).frame(width: 9, height: 9)
                    Text(s.nome).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    Text(db(vol)).font(.system(size: 11)).foregroundStyle(testo2)
                    bottone("M", acceso: mixer.muti.contains(s), colore: Stem.batteria.colore) { mixer.cambiaMuto(s) }
                    bottone("S", acceso: mixer.solo.contains(s), colore: Color(red: 1, green: 0.83, blue: 0.23)) { mixer.cambiaSolo(s) }
                }
                onda(mixer.picchi[s] ?? [], colore: s.colore).opacity(attiva ? 1 : 0.25)
                Slider(value: Binding(get: { Double(vol) },
                                      set: { mixer.volumi[s] = Float($0); mixer.aggiornaVolumi() }), in: 0...1)
                    .tint(s.colore)
                    .frame(height: 22)
            }
        }
        .padding(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 10))
        .frame(height: 86)
        .background(scheda, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(bordo))
    }

    private func bottone(_ t: String, acceso: Bool, colore: Color, azione: @escaping () -> Void) -> some View {
        Button(action: azione) {
            Text(t).font(.system(size: 13, weight: .bold))
                .frame(width: 34, height: 28)
                .background(acceso ? colore : tasto, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(acceso ? fondo : Color(white: 0.95))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(white: 0.24)))
        }
        .buttonStyle(.plain)
    }

    private func onda(_ p: [Float], colore: Color) -> some View {
        GeometryReader { g in
            let barre = max(p.count, 1)
            let w = g.size.width / CGFloat(barre)
            let avanz = mixer.durata > 0 ? mixer.posizione / mixer.durata : 0
            HStack(alignment: .center, spacing: 0) {
                ForEach(0..<p.count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(colore.opacity(Double(i) / Double(barre) <= avanz ? 1 : 0.55))
                        .frame(width: max(w - 2, 1), height: max(2, CGFloat(p[i]) * g.size.height))
                        .frame(width: w)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 18)
    }

    private var trasporto: some View {
        VStack(spacing: 8) {
            Slider(value: Binding(get: { trascina ?? mixer.posizione },
                                  set: { trascina = $0 }),
                   in: 0...max(mixer.durata, 0.1),
                   onEditingChanged: { inizio in
                       if !inizio, let t = trascina { mixer.vai(a: t); trascina = nil }
                   })
                .tint(Color(white: 0.95))
            HStack {
                Text(tempo(trascina ?? mixer.posizione))
                Spacer()
                Text(tempo(mixer.durata))
            }
            .font(.system(size: 12)).foregroundStyle(testo2)
            HStack(spacing: 20) {
                tondo("gobackward.10", 44) { mixer.indietro() }.accessibilityLabel("Indietro 10 secondi")
                Button { mixer.playPausa() } label: {
                    Image(systemName: mixer.inRiproduzione ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .frame(width: 60, height: 60)
                        .background(Color(white: 0.95), in: Circle())
                        .foregroundStyle(fondo)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mixer.inRiproduzione ? "Pausa" : "Play")
                Button { sceltaEsporta = true } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(tasto, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Esporta le tracce")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(scheda, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(bordo))
    }

    private func tondo(_ icona: String, _ d: CGFloat, azione: @escaping () -> Void) -> some View {
        Button(action: azione) {
            Image(systemName: icona).font(.system(size: 17, weight: .semibold))
                .frame(width: d, height: d)
                .background(tasto, in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func tempo(_ s: Double) -> String {
        let t = Int(max(0, s))
        return String(format: "%d:%02d", t / 60, t % 60)
    }

    private func db(_ v: Float) -> String {
        if v < 0.001 { return "-∞ dB" }
        let d = 20 * log10(v)
        return d > -0.5 ? "0 dB" : String(format: "%.0f dB", d)
    }

    private func esporta(zip: Bool) {
        do {
            let file = Stem.allCases.compactMap { tracce[$0] }
            let dir = try Esporta.cartella(file, nome: titolo)
            daCondividere = [zip ? try Esporta.zip(dir) : dir]
            mostraCondividi = true
        } catch {
            errore = "Esportazione non riuscita: \(error.localizedDescription)"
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
            try mixer.carica(r)
            tracce = r
        } catch {
            errore = error.localizedDescription
        }
        progresso = nil
    }
}
