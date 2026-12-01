// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import Cocoa
import Quartz

/// Snel bekijken met de spatiebalk, zoals in de Finder (Quick Look-venster van macOS).
/// De pagina stuurt welke bestanden geselecteerd zijn; pijltjes omhoog/omlaag in het venster
/// verplaatsen de selectie in de pagina, zodat je door een kaart kan bladeren.
final class QuickLook: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLook()
    private var urls: [URL] = []
    weak var web: WKWebViewLike?

    func handle(_ msg: [String: Any], web: WKWebViewLike) {
        self.web = web
        let open = msg["open"] as? Bool ?? true
        guard let panel = QLPreviewPanel.shared() else { return }
        if !open {
            if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible { panel.orderOut(nil) }
            return
        }
        guard let disk = msg["disk"] as? String, let root = Offload.mount(disk) else { return }
        let paths = msg["paths"] as? [String] ?? []
        urls = paths.map { root.appendingPathComponent(String($0.drop(while: { $0 == "/" }))) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        panel.dataSource = self
        panel.delegate = self
        if panel.isVisible {
            panel.reloadData()
            panel.currentPreviewItemIndex = 0
        } else if !urls.isEmpty {
            panel.makeKeyAndOrderFront(nil)
            panel.reloadData()
        }
    }

    // MARK: QLPreviewPanelDataSource
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { urls[index] as NSURL }

    // MARK: QLPreviewPanelDelegate
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        switch event.keyCode {
        case 125: web?.runJS("if(window.qlMove) qlMove(1)"); return true      // pijl omlaag
        case 126: web?.runJS("if(window.qlMove) qlMove(-1)"); return true     // pijl omhoog
        case 49, 53: panel.orderOut(nil); web?.runJS("if(window.qlClosed) qlClosed()"); return true  // spatie, esc
        default: return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        web?.runJS("if(window.qlClosed) qlClosed()")
    }
}

/// Wat QuickLook van het venster nodig heeft.
protocol WKWebViewLike: AnyObject { func runJS(_ js: String) }
