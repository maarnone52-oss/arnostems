import SwiftUI
import UIKit

/// Prepara le tracce da condividere: file singoli, una cartella o un file ZIP
enum Esporta {
    /// Copia le tracce in una cartella con il nome del brano
    static func cartella(_ tracce: [URL], nome: String) throws -> URL {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("Esporta", isDirectory: true)
        let dir = base.appendingPathComponent(nome, isDirectory: true)
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for u in tracce {
            try fm.copyItem(at: u, to: dir.appendingPathComponent(u.lastPathComponent))
        }
        return dir
    }

    /// Comprime la cartella in un file ZIP (funzione di sistema di iOS)
    static func zip(_ dir: URL) throws -> URL {
        let fm = FileManager.default
        let dest = dir.deletingLastPathComponent().appendingPathComponent(dir.lastPathComponent + ".zip")
        try? fm.removeItem(at: dest)
        var errCoord: NSError?
        var errCopia: Error?
        NSFileCoordinator().coordinate(readingItemAt: dir, options: .forUploading, error: &errCoord) { tmp in
            do { try fm.copyItem(at: tmp, to: dest) } catch { errCopia = error }
        }
        if let errCoord { throw errCoord }
        if let errCopia { throw errCopia }
        return dest
    }
}

/// Foglio di condivisione di iOS (AirDrop, File, Mail…)
struct FoglioCondividi: UIViewControllerRepresentable {
    let elementi: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: elementi, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
