import AVFoundation
import CoreML

enum Stem: String, CaseIterable, Identifiable {
    case voce, batteria, basso, chitarra, piano, altro
    var id: String { rawValue }
    var nome: String { rawValue.capitalized }
}

enum Modalita: String, CaseIterable, Identifiable {
    case quattro, sei, alta, spleeter4, spleeter5
    var id: String { rawValue }
    /// Lunghezza del blocco audio che il modello elabora
    var blocco: Int { (self == .spleeter4 || self == .spleeter5) ? 524288 : 343980 }
    var nome: String {
        switch self {
        case .quattro: "4 tracce"
        case .sei: "6 tracce (+ chitarra e piano)"
        case .alta: "4 tracce alta qualità (lenta)"
        case .spleeter4: "Spleeter 4 tracce (licenza libera)"
        case .spleeter5: "Spleeter 5 tracce (+ piano)"
        }
    }
    /// Passaggi: (file del modello, quali uscite tenere). L'alta qualità usa 4 reti, una per traccia.
    var passaggi: [(file: String, uscite: [Int])] {
        switch self {
        case .quattro: [("HTDemucs", [0, 1, 2, 3])]
        case .sei: [("HTDemucs6", [0, 1, 2, 3, 4, 5])]
        case .alta: (0..<4).map { ("HTDemucsFT\($0)", [$0]) }
        case .spleeter4: [("Spleeter4", [0, 1, 2, 3])]
        case .spleeter5: [("Spleeter5", [0, 1, 2, 3, 4])]
        }
    }
    /// Ordine delle tracce in uscita dal modello (drums, bass, other, vocals[, guitar, piano])
    var ordine: [Stem] {
        switch self {
        case .sei: [.batteria, .basso, .altro, .voce, .chitarra, .piano]
        case .spleeter4: [.voce, .batteria, .basso, .altro]
        case .spleeter5: [.voce, .piano, .batteria, .basso, .altro]
        default: [.batteria, .basso, .altro, .voce]
        }
    }
}

enum ErroreSeparazione: LocalizedError {
    case modelloMancante, audio(String)
    var errorDescription: String? {
        switch self {
        case .modelloMancante: "Modello Demucs non trovato nell'app."
        case .audio(let m): "Audio: \(m)"
        }
    }
}

/// Separazione con Demucs (HTDemucs) su Core ML, tutto offline.
struct Separator {
    let modalita: Modalita
    static let sr: Double = 44100
    static let L = 343980            // lunghezza blocco del modello (7,8 s)

    func separa(url: URL, cartella: URL, progresso: @escaping (Double) -> Void) async throws -> [Stem: URL] {
        try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
        var (sx, dx) = try leggiStereo44k(url)
        let n = sx.count
        guard n > 0 else { throw ErroreSeparazione.audio("file vuoto") }

        // Normalizzazione come in Demucs
        var somma = 0.0, somma2 = 0.0
        for i in 0..<n { let m = Double(sx[i] + dx[i]) / 2; somma += m; somma2 += m * m }
        // Demucs vuole il segnale normalizzato; Spleeter lo vuole così com'è
        let spleeter = modalita == .spleeter4 || modalita == .spleeter5
        let media: Float = spleeter ? 0 : Float(somma / Double(n))
        let dev: Float = spleeter ? 1 : Float(max(sqrt(max(somma2 / Double(n) - Double(somma / Double(n) * somma / Double(n)), 0)), 1e-8))
        for i in 0..<n { sx[i] = (sx[i] - media) / dev; dx[i] = (dx[i] - media) / dev }

        let L = modalita.blocco
        let passo = L * 3 / 4
        // Peso triangolare per sovrapporre i blocchi
        var peso = [Float](repeating: 0, count: L)
        for i in 0..<L { peso[i] = Float(min(i + 1, L - i)) }
        let S = modalita.ordine.count
        var uscita = [[Float]](repeating: [Float](repeating: 0, count: n), count: S * 2)
        var pesoTot = [Float](repeating: 0, count: n)

        let input = try MLMultiArray(shape: [1, 2, NSNumber(value: L)], dataType: .float32)
        let pIn = input.dataPointer.bindMemory(to: Float.self, capacity: 2 * L)
        let blocchi = max(1, Int(ceil(Double(max(n - L, 0)) / Double(passo))) + 1)
        let passaggi = modalita.passaggi
        let totaleBlocchi = blocchi * passaggi.count
        var fatti = 0

        for (np, pass) in passaggi.enumerated() {
            guard let murl = Bundle.main.url(forResource: pass.file, withExtension: "mlmodelc") else {
                throw ErroreSeparazione.modelloMancante
            }
            let cfg = MLModelConfiguration()
            cfg.computeUnits = .cpuOnly
            let modello = try MLModel(contentsOf: murl, configuration: cfg)

            var inizio = 0
            while true {
                let quanti = min(L, n - inizio)
                for i in 0..<(2 * L) { pIn[i] = 0 }
                for i in 0..<quanti { pIn[i] = sx[inizio + i]; pIn[L + i] = dx[inizio + i] }

                let dati = try MLDictionaryFeatureProvider(dictionary: ["mix": input])
                let ris = try await modello.prediction(from: dati)
                guard let o = ris.featureValue(for: "stems")?.multiArrayValue else {
                    throw ErroreSeparazione.audio("uscita del modello mancante")
                }
                let st = o.strides.map { $0.intValue }
                let leggi: (Int) -> Float
                if o.dataType == .float16 {
                    let p = o.dataPointer.bindMemory(to: Float16.self, capacity: o.count)
                    leggi = { Float(p[$0]) }
                } else {
                    let p = o.dataPointer.bindMemory(to: Float.self, capacity: o.count)
                    leggi = { p[$0] }
                }
                for s in pass.uscite {
                    for c in 0..<2 {
                        let base = s * st[1] + c * st[2]
                        let k = s * 2 + c
                        uscita[k].withUnsafeMutableBufferPointer { u in
                            for i in 0..<quanti { u[inizio + i] += leggi(base + i * st[3]) * peso[i] }
                        }
                    }
                }
                if np == 0 { for i in 0..<quanti { pesoTot[inizio + i] += peso[i] } }

                fatti += 1
                progresso(min(0.97, Double(fatti) / Double(totaleBlocchi)))
                await Task.yield()
                if inizio + L >= n { break }
                inizio += passo
            }
        }

        // Scrittura WAV
        let base = url.deletingPathExtension().lastPathComponent
        let formato = AVAudioFormat(standardFormatWithSampleRate: Self.sr, channels: 2)!
        var urls: [Stem: URL] = [:]
        for (indice, stem) in modalita.ordine.enumerated() {
            let u = cartella.appendingPathComponent("\(base) - \(stem.nome).wav")
            try? FileManager.default.removeItem(at: u)
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Self.sr,
                AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
            ]
            let f = try AVAudioFile(forWriting: u, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let blocco = 65536
            let buf = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: AVAudioFrameCount(blocco))!
            var pos = 0
            let k = indice * 2
            while pos < n {
                let q = min(blocco, n - pos)
                let l = buf.floatChannelData![0], r = buf.floatChannelData![1]
                for i in 0..<q {
                    let w = max(pesoTot[pos + i], 1e-6)
                    l[i] = uscita[k][pos + i] / w * dev + media
                    r[i] = uscita[k + 1][pos + i] / w * dev + media
                }
                buf.frameLength = AVAudioFrameCount(q)
                try f.write(from: buf)
                pos += q
            }
            urls[stem] = u
        }
        progresso(1)
        return urls
    }

    /// Legge qualsiasi file audio e lo porta a 44,1 kHz stereo float.
    private func leggiStereo44k(_ url: URL) throws -> ([Float], [Float]) {
        let file = try AVAudioFile(forReading: url)
        let inF = file.processingFormat
        let ch = Int(inF.channelCount)
        let outF = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sr,
                                 channels: inF.channelCount, interleaved: false)!
        guard let conv = AVAudioConverter(from: inF, to: outF) else {
            throw ErroreSeparazione.audio("formato non supportato")
        }
        var sx: [Float] = [], dx: [Float] = []
        let stima = Int(Double(file.length) * Self.sr / inF.sampleRate) + 4096
        sx.reserveCapacity(stima); dx.reserveCapacity(stima)
        let inBuf = AVAudioPCMBuffer(pcmFormat: inF, frameCapacity: 32768)!
        let outBuf = AVAudioPCMBuffer(pcmFormat: outF, frameCapacity: 40000)!
        var fine = false
        while true {
            var errore: NSError?
            let stato = conv.convert(to: outBuf, error: &errore) { _, stat in
                if fine { stat.pointee = .endOfStream; return nil }
                do {
                    try file.read(into: inBuf)
                } catch { fine = true; stat.pointee = .endOfStream; return nil }
                if inBuf.frameLength == 0 { fine = true; stat.pointee = .endOfStream; return nil }
                stat.pointee = .haveData
                return inBuf
            }
            if let errore { throw errore }
            let q = Int(outBuf.frameLength)
            if q > 0 {
                let a = outBuf.floatChannelData![0]
                let b = outBuf.floatChannelData![ch > 1 ? 1 : 0]
                sx.append(contentsOf: UnsafeBufferPointer(start: a, count: q))
                dx.append(contentsOf: UnsafeBufferPointer(start: b, count: q))
            }
            if stato == .endOfStream || stato == .error || (fine && q == 0) { break }
        }
        return (sx, dx)
    }
}
