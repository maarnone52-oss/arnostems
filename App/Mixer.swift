import AVFoundation

@MainActor
final class Mixer: ObservableObject {
    @Published var volumi: [Stem: Float] = Dictionary(uniqueKeysWithValues: Stem.allCases.map { ($0, 1) })
    @Published var muti: Set<Stem> = []
    @Published var inRiproduzione = false

    private let engine = AVAudioEngine()
    private var nodi: [Stem: AVAudioPlayerNode] = [:]
    private var file: [Stem: AVAudioFile] = [:]

    func carica(_ tracce: [Stem: URL]) throws {
        ferma()
        for n in nodi.values { engine.detach(n) }
        nodi = [:]; file = [:]
        try AVAudioSession.sharedInstance().setCategory(.playback)
        try AVAudioSession.sharedInstance().setActive(true)
        for s in Stem.allCases {
            guard let u = tracce[s] else { continue }
            let f = try AVAudioFile(forReading: u)
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: engine.mainMixerNode, format: f.processingFormat)
            nodi[s] = n; file[s] = f
        }
        aggiornaVolumi()
    }

    func playPausa() {
        if inRiproduzione { ferma(); return }
        do {
            if !engine.isRunning { try engine.start() }
            for (s, n) in nodi { if let f = file[s] { n.scheduleFile(f, at: nil) } }
            let t = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.1))
            for n in nodi.values { n.play(at: t) }
            inRiproduzione = true
        } catch { print(error) }
    }

    func ferma() {
        for n in nodi.values { n.stop() }
        inRiproduzione = false
    }

    func aggiornaVolumi() {
        for (s, n) in nodi { n.volume = muti.contains(s) ? 0 : (volumi[s] ?? 1) }
    }
}
