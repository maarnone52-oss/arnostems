import SwiftUI

struct InfoView: View {
    @Environment(\.dismiss) private var chiudi

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ARNOSTEMS").font(.system(size: 26, weight: .bold))
                        Text("Versione 1.1 · © 2026 Maurizio Arnone").foregroundStyle(.secondary)
                    }
                    sezione("Cosa fa", "Separa un brano in tracce (voce, batteria, basso, chitarra, piano, altro) direttamente sull'iPhone, senza internet. Nessun dato viene inviato o raccolto.")
                    sezione("Uso delle tracce", "Le tracce separate sono destinate esclusivamente a uso personale, studio ed esercizio. L'utente è responsabile di avere i diritti sui brani che elabora.")
                    sezione("Riconoscimenti", "La separazione si basa su Demucs (Hybrid Transformer Demucs), sviluppato da Alexandre Défossez e Simon Rouard presso Meta AI Research.\nhttps://github.com/facebookresearch/demucs\n\nRouard, Massa, Défossez, \"Hybrid Transformers for Music Source Separation\", ICASSP 2023.")
                    sezione("Spleeter", "Le modalità Spleeter usano i modelli di Spleeter di Deezer Research (R. Hennequin, A. Khlif, F. Voituret, M. Moussallam), distribuiti con licenza MIT.\nhttps://github.com/deezer/spleeter\nCopyright (c) 2019-present Deezer SA.")
                    sezione("Licenza di Demucs (MIT)", """
                    MIT License

                    Copyright (c) Meta Platforms, Inc. and affiliates.

                    Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

                    The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

                    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
                    """, piccolo: true)
                    sezione("Grafica", "Musicisti animati e interfaccia: © 2026 Maurizio Arnone.")
                }
                .padding()
            }
            .navigationTitle("Informazioni")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func sezione(_ titolo: String, _ testo: String, piccolo: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titolo).font(.headline)
            Text(testo).font(piccolo ? .system(size: 12) : .body).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }
}
