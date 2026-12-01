import SwiftUI
import WebKit

extension Stem {
    /// Animazioni del musicista in testa alla traccia
    var animazioni: [String] {
        switch self {
        case .batteria: ["batteria"]
        case .basso: ["basso"]
        case .chitarra: ["chitarra"]
        case .piano: ["piano"]
        case .voce: ["voce1", "voce2"]
        case .altro: ["altro"]
        }
    }
}

/// Silhouette animata (SVG) che si muove solo mentre il brano suona
struct Animazione: UIViewRepresentable {
    let nome: String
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
        let html = """
        <html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;background:transparent;height:100%;overflow:hidden}
        svg{width:100%;height:100%;filter:invert(1);transition:opacity .2s}
        .p *{animation-play-state:paused!important}
        .g svg{opacity:.28}</style></head>
        <body class="\(classe)">\(svg)</body></html>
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
