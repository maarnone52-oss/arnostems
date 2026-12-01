import SwiftUI
import WebKit

extension Stem {
    /// Animazione del musicista (file SVG) e numero di fari che la illuminano
    var animazione: String { rawValue }
    var fasci: Int {
        switch self {
        case .voce: 2
        case .altro: 4
        default: 2
        }
    }
}

/// Palco animato: musicista + fari colorati a tempo. Si muove solo mentre il brano suona.
struct Animazione: UIViewRepresentable {
    let nome: String
    let fasci: Int
    let suona: Bool
    let attiva: Bool

    final class Coordinatore: NSObject, WKNavigationDelegate {
        var classe = "p"
        var caricata = false
        func webView(_ w: WKWebView, didFinish navigation: WKNavigation!) {
            caricata = true
            w.evaluateJavaScript("document.body.className='\(classe)'")
        }
    }

    func makeCoordinator() -> Coordinatore { Coordinatore() }

    private var classe: String { (suona ? "" : "p ") + (attiva ? "" : "g") }

    private func luci(_ cima: Bool) -> String {
        (0..<fasci).map { k in
            let left = (Double(k) + 0.5) / Double(fasci) * 100
            let tipo = ["", "b1", "b2", "b3"][k % 4]
            return "<i class=\"b \(cima ? "t " : "")\(tipo)\" style=\"left:\(left)%\"></i>"
        }.joined()
    }

    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        w.isOpaque = false
        w.backgroundColor = .clear
        w.scrollView.backgroundColor = .clear
        w.scrollView.isScrollEnabled = false
        w.isUserInteractionEnabled = false
        w.navigationDelegate = context.coordinator
        context.coordinator.classe = classe
        var svg = ""
        if let u = Bundle.main.url(forResource: nome, withExtension: "svg"),
           let s = try? String(contentsOf: u, encoding: .utf8) { svg = s }
        let lamps = (0..<fasci).map { _ in "<b></b>" }.joined()
        let html = """
        <html><head><meta name="viewport" content="width=device-width,initial-scale=1"><style>
        html,body{margin:0;height:100%;overflow:hidden;background:#0B0B0D}
        .st{position:absolute;inset:0;isolation:isolate}
        .fig{position:absolute;inset:0}
        .fig svg{width:100%;height:100%;filter:invert(1)}
        .b{position:absolute;top:0;width:52px;height:100%;margin-left:-26px;clip-path:polygon(42% 0,58% 0,100% 100%,0 100%);-webkit-mask-image:linear-gradient(#000,transparent 95%);opacity:.3;transform-origin:50% 0;animation:col 2.4s infinite steps(1),pul .6s infinite,swg 2.4s infinite ease-in-out}
        .tops{position:absolute;inset:0;mix-blend-mode:multiply}
        .t{opacity:.62;animation:col 2.4s infinite steps(1),pul2 .6s infinite,swg 2.4s infinite ease-in-out}
        .b1{animation-name:col1,pul,swg2}.b2{animation-name:col2,pul,swg}.b3{animation-name:col3,pul,swg2}
        .t.b1{animation-name:col1,pul2,swg2}.t.b2{animation-name:col2,pul2,swg}.t.b3{animation-name:col3,pul2,swg2}
        .lamps{position:absolute;top:0;left:0;right:0;display:flex;justify-content:space-around}
        .lamps b{width:10px;height:4px;background:#2C2E33;border-radius:0 0 2px 2px}
        @keyframes col{0%,24%{background:#ff1744}25%,49%{background:#2979ff}50%,74%{background:#ffea00}75%,100%{background:#d500f9}}
        @keyframes col1{0%,24%{background:#2979ff}25%,49%{background:#00e676}50%,74%{background:#ff1744}75%,100%{background:#ff9100}}
        @keyframes col2{0%,24%{background:#ffea00}25%,49%{background:#ff1744}50%,74%{background:#d500f9}75%,100%{background:#2979ff}}
        @keyframes col3{0%,24%{background:#d500f9}25%,49%{background:#ff9100}50%,74%{background:#2979ff}75%,100%{background:#00e676}}
        @keyframes pul{0%{opacity:.34}30%{opacity:.2}100%{opacity:.24}}
        @keyframes pul2{0%{opacity:.72}30%{opacity:.5}100%{opacity:.56}}
        @keyframes swg{0%,100%{transform:rotate(-9deg)}50%{transform:rotate(7deg)}}
        @keyframes swg2{0%,100%{transform:rotate(8deg)}50%{transform:rotate(-8deg)}}
        .p *{animation-play-state:paused!important}
        .g .st{opacity:.3;filter:grayscale(1)}
        </style></head><body class="\(classe)"><div class="st">\(luci(false))<div class="fig">\(svg)</div><div class="tops">\(luci(true))</div><div class="lamps">\(lamps)</div></div></body></html>
        """
        w.loadHTMLString(html, baseURL: nil)
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {
        let c = classe
        guard c != context.coordinator.classe else { return }
        context.coordinator.classe = c
        if context.coordinator.caricata {
            w.evaluateJavaScript("document.body.className='\(c)'")
        }
    }
}
