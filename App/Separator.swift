import AVFoundation

enum Stem: String, CaseIterable, Identifiable {
    case voce, batteria, basso, altro
    var id: String { rawValue }
    var nome: String { rawValue.capitalized }
}

/// Motore di separazione. Versione 0.1: SEGNAPOSTO.
/// Copia il brano originale nelle 4 tracce, solo per collaudare app, mixer ed esportazione.
/// Nella prossima versione qui verrà usato il modello Demucs su Core ML (chip neurale).
struct Separator {
    func separa(url: URL, cartella: URL, progresso: @escaping (Double) -> Void) async throws -> [Stem: URL] {
        try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
        let input = try AVAudioFile(forReading: url)
        let formato = input.processingFormat
        let totale = Double(input.length)
        var uscite: [Stem: AVAudioFile] = [:]
        var urls: [Stem: URL] = [:]
        let base = url.deletingPathExtension().lastPathComponent
        for s in Stem.allCases {
            let u = cartella.appendingPathComponent("\(base) - \(s.nome).wav")
            try? FileManager.default.removeItem(at: u)
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: formato.sampleRate,
                AVNumberOfChannelsKey: formato.channelCount,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]
            uscite[s] = try AVAudioFile(forWriting: u, settings: settings,
                                        commonFormat: .pcmFormatFloat32, interleaved: false)
            urls[s] = u
        }
        let blocco: AVAudioFrameCount = 65536
        guard let buf = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: blocco) else { return urls }
        while input.framePosition < input.length {
            try input.read(into: buf, frameCount: blocco)
            for s in Stem.allCases { try uscite[s]?.write(from: buf) }
            progresso(Double(input.framePosition) / max(totale, 1))
            await Task.yield()
        }
        return urls
    }
}
