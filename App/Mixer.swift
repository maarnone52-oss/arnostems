import AVFoundation
import SwiftUI

@MainActor
final class Mixer: ObservableObject {
    @Published var volumi: [Stem: Float] = Dictionary(uniqueKeysWithValues: Stem.allCases.map { ($0, 1) })
    @Published var muti: Set<Stem> = []
    @Published var solo: Set<Stem> = []
    @Published var inRiproduzione = false
    @Published var posizione: Double = 0
    @Published var durata: Double = 0
    @Published var picchi: [Stem: [Float]] = [:]

    private let engine = AVAudioEngine()
    private var nodi: [Stem: AVAudioPlayerNode] = [:]
    private var file: [Stem: AVAudioFile] = [:]
    private var posInizio: Double = 0
    private var timer: Timer?
    private var sr: Double = 44100

    func carica(_ tracce: [Stem: URL]) throws {
        ferma()
        for n in nodi.values { engine.detach(n) }
        nodi = [:]; file = [:]; picchi = [:]; solo = []; muti = []
        posizione = 0
        try AVAudioSession.sharedInstance().setCategory(.playback)
        try AVAudioSession.sharedInstance().setActive(true)
        for s in Stem.allCases {
            guard let u = tracce[s] else { continue }
            let f = try AVAudioFile(forReading: u)
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: engine.mainMixerNode, format: f.processingFormat)
            nodi[s] = n; file[s] = f
            sr = f.processingFormat.sampleRate
            durata = Double(f.length) / sr
            picchi[s] = Self.calcolaPicchi(u, barre: 60)
        }
        aggiornaVolumi()
    }

    /// Forma d'onda semplificata: il picco di ogni tratto del brano (0...1)
    static func calcolaPicchi(_ url: URL, barre: Int) -> [Float] {
        guard let f = try? AVAudioFile(forReading: url),
              let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 65536) else { return [] }
        let tot = max(Int(f.length), 1)
        var res = [Float](repeating: 0, count: barre)
        var pos = 0
        while (try? f.read(into: buf)) != nil, buf.frameLength > 0 {
            let q = Int(buf.frameLength)
            let ch = Int(buf.format.channelCount)
            for c in 0..<ch {
                let p = buf.floatChannelData![c]
                var i = 0
                while i < q {
                    let b = min(barre - 1, (pos + i) * barre / tot)
                    res[b] = max(res[b], abs(p[i]))
                    i += 16
                }
            }
            pos += q
        }
        let m = max(res.max() ?? 1, 0.0001)
        return res.map { $0 / m }
    }

    func playPausa() {
        if inRiproduzione { pausa() } else { suona() }
    }

    private func suona() {
        do {
            if !engine.isRunning { try engine.start() }
            if posizione >= durata - 0.05 { posizione = 0 }
            let inizio = AVAudioFramePosition(posizione * sr)
            for (s, n) in nodi {
                guard let f = file[s] else { continue }
                n.stop()
                let resto = f.length - inizio
                if resto > 0 { n.scheduleSegment(f, startingFrame: inizio, frameCount: AVAudioFrameCount(resto), at: nil) }
            }
            let t = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.08))
            for n in nodi.values { n.play(at: t) }
            posInizio = posizione
            inRiproduzione = true
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.aggiornaTempo() }
            }
        } catch { print(error) }
    }

    private func aggiornaTempo() {
        guard inRiproduzione, let n = nodi.values.first,
              let nt = n.lastRenderTime, let pt = n.playerTime(forNodeTime: nt) else { return }
        let p = posInizio + max(0, Double(pt.sampleTime) / pt.sampleRate)
        if p >= durata { pausa(); posizione = 0; return }
        posizione = p
    }

    private func pausa() {
        for n in nodi.values { n.stop() }
        timer?.invalidate(); timer = nil
        inRiproduzione = false
    }

    func ferma() { pausa(); posizione = 0 }

    func vai(a t: Double) {
        let suonava = inRiproduzione
        pausa()
        posizione = min(max(0, t), durata)
        if suonava { suona() }
    }

    func indietro() { vai(a: posizione - 10) }

    func attiva(_ s: Stem) -> Bool {
        if muti.contains(s) { return false }
        return solo.isEmpty || solo.contains(s)
    }

    func aggiornaVolumi() {
        for (s, n) in nodi { n.volume = attiva(s) ? (volumi[s] ?? 1) : 0 }
    }

    func cambiaMuto(_ s: Stem) {
        if muti.contains(s) { muti.remove(s) } else { muti.insert(s) }
        aggiornaVolumi()
    }

    func cambiaSolo(_ s: Stem) {
        if solo.contains(s) { solo.remove(s) } else { solo.insert(s) }
        aggiornaVolumi()
    }
}
