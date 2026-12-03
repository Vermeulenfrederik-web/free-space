// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import AppKit
import AVFoundation
import ImageIO
import WebKit

/// Een geheugenkaart van een camera controleren: staat alles al op een SSD en/of HDD?
/// Er wordt niets op de kaart gewijzigd.
enum CardCheck {
    static let videoExt: Set<String> = ["mp4", "mov", "mxf", "mts", "m2ts", "avi", "braw", "r3d", "crm", "nev", "mkv", "insv", "360", "rdc"]
    static let photoExt: Set<String> = ["jpg", "jpeg", "cr2", "cr3", "nef", "nrw", "arw", "raf", "dng", "heic", "hif", "png",
                                        "tif", "tiff", "orf", "rw2", "gpr", "srw", "pef", "insp", "psd", "psb"]
    static let audioExt: Set<String> = ["wav", "mp3", "aac", "m4a", "bwf"]
    /// Mappen met camera-systeembestanden (miniaturen, databases): niet meetellen.
    static let systemDirs: Set<String> = ["THMBNL", "MISC", "AVF_INFO", "SUB", "GENERAL", "CANONMSC", "EOSMISC", "ML", "UTILITY", "MEDIAPRO.XML"]

    struct Item {
        let name: String
        let rel: String
        let size: Int64
        let mtime: Double
        let kind: String          // video, foto, audio
        var index = 0
        var hits: [[String: Any]] = []
        var thumb: Data? = nil
        var where_: String = ""
        var onSSD = false, onHDD = false, onMac = false, onOther = false
        var safe: Bool { onHDD }
        var status: String {
            if onSSD && onHDD { return "ssdhdd" }
            if onHDD { return "hdd" }
            if onSSD { return "ssd" }
            if onMac || onOther { return "mac" }
            return "none"
        }
    }

    // MARK: inlezen

    static func mediaItems(_ root: URL, entries: [Entry]) -> [Item] {
        var out: [Item] = []
        for e in entries where !e.isDir {
            let parts = e.rel.split(separator: "/").map(String.init)
            if parts.dropLast().contains(where: { systemDirs.contains($0.uppercased()) }) { continue }
            let x = Indexer.ext(e.name)
            let kind = videoExt.contains(x) ? "video" : photoExt.contains(x) ? "foto" : audioExt.contains(x) ? "audio" : ""
            if kind.isEmpty { continue }
            out.append(Item(name: e.name, rel: e.rel, size: e.size, mtime: e.mtime, kind: kind))
        }
        out.sort { $0.mtime < $1.mtime }
        for k in out.indices { out[k].index = k }
        return out
    }

    // MARK: thumbnails

    /// Klein beeldje: eerst dat van de camera zelf (THM of Sony-JPG), anders uit de foto of video.
    static func thumbnail(root: URL, item: Item) -> Data? {
        let url = root.appendingPathComponent(String(item.rel.dropFirst()))
        let base = url.deletingPathExtension().lastPathComponent
        let fm = FileManager.default
        // Canon e.a.: MVI_0001.THM naast de clip
        for ext in ["THM", "thm"] {
            let thm = url.deletingLastPathComponent().appendingPathComponent(base + "." + ext)
            if fm.fileExists(atPath: thm.path), let d = scaled(thm) { return d }
        }
        // Sony: PRIVATE/M4ROOT/THMBNL/C0001T01.JPG bij PRIVATE/M4ROOT/CLIP/C0001.MP4
        let sony = url.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("THMBNL").appendingPathComponent(base + "T01.JPG")
        if fm.fileExists(atPath: sony.path), let d = scaled(sony) { return d }
        if item.kind == "foto" { return scaled(url) ?? quickLook(url) }
        if item.kind == "video" && item.name.lowercased().hasSuffix(".rdc") == false { return videoFrame(url) ?? quickLook(url) }
        return nil
    }

    /// Een beeld (ook RAW: de camera stopt er een voorbeeld in) verkleinen tot 320 pixels breed.
    static func scaled(_ url: URL) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 240]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return jpeg(cg)
    }

    static func videoFrame(_ url: URL) -> Data? {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 240, height: 240)
        let dur = CMTimeGetSeconds(asset.duration)
        let t = CMTime(seconds: dur.isFinite && dur > 2 ? dur * 0.1 : 0, preferredTimescale: 600)
        guard let cg = try? gen.copyCGImage(at: t, actualTime: nil) else { return nil }
        return jpeg(cg)
    }

    static func jpeg(_ cg: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cg)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.6])
    }

    // MARK: controleren

    /// Waar te controleren: de catalogus die nu open staat (ook de kopie op deze Mac), plus andere bereikbare.
    static func endpoints() -> [(name: String, base: URL, writable: Bool)] {
        var out: [(String, URL, Bool)] = []
        let store = CatalogStore.shared
        var active: (URL, Bool)? = nil
        DispatchQueue.main.sync {
            if let app = NSApp.delegate as? AppDelegate, let u = app.main.activeURL { active = (u, app.main.isOnline) }
        }
        if let a = active, let c = store.selected { out.append((c.name + (a.1 ? "" : " (kopie op deze Mac)"), a.0, a.1)) }
        for c in store.catalogs where c.id != store.selectedID {
            if let b = c.baseURL, API.reachable(b) { out.append((c.name, b, true)) }
        }
        return out
    }

    /// Stap 1: kaart lezen en in de catalogus(sen) opzoeken.
    static func check(_ root: URL, name: String, status: @escaping (String) -> Void, cancelled: () -> Bool) throws
        -> (items: [Item], checked: [String], writable: [URL]) {
        status("Kaart lezen…")
        let entries = try Indexer.scan(root, skipDirs: Indexer.cardSkip, progress: { n, _, _ in status("Kaart lezen: \(Jobs.num(n)) bestanden") }, cancelled: cancelled)
        var items = mediaItems(root, entries: entries)
        appLog("Kaart \(name): \(entries.count) items gelezen, \(items.count) foto's/clips")
        status("Opzoeken in de catalogus…")
        let eps = endpoints()
        appLog("Kaart \(name): controleren in \(eps.map { $0.name })")
        var okNames: [String] = []
        for ep in eps {
            var i = 0
            var ok = true
            while i < items.count {
                if cancelled() { throw CancelledError() }
                let part = items[i..<min(i + 2000, items.count)]
                let files = part.map { ["name": $0.name, "size": $0.size, "mtime": $0.mtime] as [String: Any] }
                guard let r = try? API.post(ep.base, "api/card_check", ["files": files]),
                      let res = r["results"] as? [[[String: Any]]] else { ok = false; break }
                for (k, hits) in res.enumerated() where i + k < items.count {
                    items[i + k].hits += hits.map { (h: [String: Any]) -> [String: Any] in
                        var x = h
                        x["catalog"] = ep.name
                        return x
                    }
                }
                i += 2000
            }
            if ok { okNames.append(ep.name) } else { appLog("Kaart \(name): controleren in \(ep.name) mislukt") }
        }
        for k in items.indices {
            var places: [String] = []
            for h in items[k].hits {
                switch h["kind"] as? String {
                case "hdd": items[k].onHDD = true
                case "ssd": items[k].onSSD = true
                case "intern": items[k].onMac = true
                default: items[k].onOther = true
                }
                if let d = h["disk"] as? String, !places.contains(d) { places.append(d) }
            }
            items[k].where_ = places.joined(separator: ", ")
        }
        return (items, okNames, eps.filter { $0.writable }.map { $0.base })
    }

    /// Stap 2: beeldjes maken (max. 1500), tonen, en naar de catalogus sturen als die er nog geen heeft.
    static func thumbs(_ root: URL, items: [Item], writable: [URL], show: @escaping (Int, Data) -> Void,
                       status: @escaping (String) -> Void, cancelled: () -> Bool, later: [URL] = []) {
        let limit = min(items.count, 1500)
        var made: [(String, Data)] = []
        var sent = 0
        // telkens per 20 meteen in de catalogus zetten, zodat de pagina ze al toont terwijl de rest nog gemaakt wordt
        func flush() {
            guard sent < made.count else { return }
            let part = Array(made[sent..<made.count])
            sent = made.count
            for base in writable {
                let keys = part.map { $0.0 }
                var have = Set<String>()
                if let r = try? API.post(base, "api/thumbs_have", ["keys": keys]), let h = r["have"] as? [String] { have.formUnion(h) }
                let batch = part.filter { !have.contains($0.0) }.map { ["k": $0.0, "d": $0.1.base64EncodedString()] as [String: Any] }
                if !batch.isEmpty { _ = try? API.post(base, "api/thumb_upload", ["items": batch]) }
            }
        }
        for k in 0..<limit {
            if cancelled() { flush(); return }
            if k % 10 == 0 { status("Beeldjes maken: \(k) van \(limit)") }
            if let d = autoreleasepool(invoking: { thumbnail(root: root, item: items[k]) }) {
                show(k, d)
                made.append(("\(items[k].name.lowercased())|\(items[k].size)", d))
                if made.count - sent >= 20 { flush() }
            }
        }
        flush()
        status("")
        appLog("Kaart: \(made.count) beeldjes gemaakt")
        // daarna rustig naar Home Assistant, in kleine stukjes, zodat de Pi niet overbelast raakt
        for base in later where API.reachable(base) {
            var have = Set<String>()
            var i = 0
            while i < made.count {
                let keys = made[i..<min(i + 500, made.count)].map { $0.0 }
                if let r = try? API.post(base, "api/thumbs_have", ["keys": keys]), let h = r["have"] as? [String] { have.formUnion(h) }
                i += 500
            }
            var batch: [[String: Any]] = []
            for (key, d) in made where !have.contains(key) {
                batch.append(["k": key, "d": d.base64EncodedString()])
                if batch.count == 10 {
                    _ = try? API.post(base, "api/thumb_upload", ["items": batch])
                    batch = []
                    Thread.sleep(forTimeInterval: 0.3)
                }
            }
            if !batch.isEmpty { _ = try? API.post(base, "api/thumb_upload", ["items": batch]) }
            appLog("Kaart: beeldjes naar Home Assistant gestuurd")
        }
    }
}

// MARK: - het overzicht

final class CardReportWindow: NSWindowController, WKNavigationDelegate {
    private static var open: [CardReportWindow] = []
    private let web = WKWebView()
    private var loaded = false
    private var pending: [String] = []

    /// Venster meteen openen (met "bezig…"), het resultaat komt er later in.
    static func start(name: String) -> CardReportWindow {
        let w = CardReportWindow(name: name)
        open.append(w)
        w.showWindow(nil)
        w.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return w
    }

    init(name: String) {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        win.title = "Kaart \(name)"
        win.appearance = NSAppearance(named: .darkAqua)
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.contentView = web
        web.navigationDelegate = self
        load(CardReportWindow.progressPage(name: name))
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: win, queue: .main) { [weak self] _ in
            CardReportWindow.open.removeAll { $0 === self }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func load(_ html: String) {
        loaded = false
        pending = []
        web.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        for js in pending { web.evaluateJavaScript(js, completionHandler: nil) }
        pending = []
    }

    private func js(_ code: String) {
        if loaded { web.evaluateJavaScript(code, completionHandler: nil) } else { pending.append(code) }
    }

    func setProgress(_ text: String) {
        let t = text.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "'", with: "\\'")
        js("var p=document.getElementById('prog'); if(p) p.textContent='\(t)';")
    }

    func showResult(name: String, items: [CardCheck.Item], checked: [String]) {
        load(CardReportWindow.html(name: name, items: items, checked: checked))
    }

    func setThumb(_ k: Int, _ d: Data) {
        js("setThumb(\(k),'data:image/jpeg;base64,\(d.base64EncodedString())');")
    }

    func showError(_ text: String) {
        load("<html><body style=\"background:#0f1115;color:#ffb4a8;font:14px -apple-system;padding:30px\">\(CardReportWindow.esc(text))</body></html>")
    }

    static func progressPage(name: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body{background:#0f1115;color:#e6e8eb;font:14px -apple-system,system-ui;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
        .b{text-align:center} h2{margin:0 0 10px} #prog{color:#8b949e}
        .sp{width:28px;height:28px;border:3px solid #2a2f37;border-top-color:#f5a524;border-radius:50%;margin:0 auto 16px;animation:r 1s linear infinite}
        @keyframes r{to{transform:rotate(360deg)}}
        </style></head><body><div class="b"><div class="sp"></div><h2>Kaart \(esc(name)) controleren</h2><div id="prog">Bezig…</div></div></body></html>
        """
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func html(name: String, items: [CardCheck.Item], checked: [String]) -> String {
        let total = items.count
        let size = items.reduce(Int64(0)) { $0 + $1.size }
        let both = items.filter { $0.status == "ssdhdd" }.count
        let hddOnly = items.filter { $0.status == "hdd" }.count
        let ssdOnly = items.filter { $0.status == "ssd" }
        let mac = items.filter { $0.status == "mac" }
        let none = items.filter { $0.status == "none" }
        let noneSize = none.reduce(Int64(0)) { $0 + $1.size }
        let notSafe = items.filter { !$0.safe }
        let notSafeSize = notSafe.reduce(Int64(0)) { $0 + $1.size }

        var head: String
        var cls: String
        if checked.isEmpty {
            head = "Kon niet controleren: geen catalogus bereikbaar, of de add-on op Home Assistant is nog niet bijgewerkt (0.12.9 nodig)."; cls = "warn"
        } else if total == 0 {
            head = "Geen foto's, video of audio gevonden op deze kaart."; cls = "warn"
        } else if notSafe.isEmpty {
            head = "Alles staat op een HDD (\(Jobs.num(total)) bestanden, \(Jobs.bytes(size)))."; cls = "ok"
        } else if none.isEmpty {
            head = "Alles staat al ergens, maar \(Jobs.num(notSafe.count)) bestanden (\(Jobs.bytes(notSafeSize))) staan nog niet op een HDD."; cls = "mid"
        } else {
            head = "\(Jobs.num(none.count)) bestanden (\(Jobs.bytes(noneSize))) staan nog nergens."; cls = "bad"
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "nl_BE")
        df.dateFormat = "EEEE d MMMM yyyy"
        let tf = DateFormatter()
        tf.dateFormat = "HH:mm"
        var days: [(String, [CardCheck.Item])] = []
        for it in items {
            let d = df.string(from: Date(timeIntervalSince1970: it.mtime))
            if let i = days.firstIndex(where: { $0.0 == d }) { days[i].1.append(it) } else { days.append((d, [it])) }
        }
        let label = ["ssdhdd": "SSD en HDD", "hdd": "HDD", "ssd": "Alleen SSD", "mac": "Alleen Mac", "none": "Nergens"]
        var body = ""
        for (day, list) in days.reversed() {
            let ds = list.reduce(Int64(0)) { $0 + $1.size }
            let bad = list.filter { !$0.safe }.count
            let dayTitle: String = day.prefix(1).uppercased() + String(day.dropFirst())
            let badTxt: String = bad > 0 ? " · \(bad) nog niet op een HDD" : ""
            body += "<h3>\(esc(dayTitle)) <span>\(Jobs.num(list.count)) bestanden · \(Jobs.bytes(ds))\(badTxt)</span></h3><div class=\"grid\">"
            for it in list {
                let img = "<div class=\"noimg\" id=\"i\(it.index)\">\(esc(it.kind))</div>"
                let tip = it.where_.isEmpty ? "Staat op geen enkele schijf in de catalogus" : "Staat op: " + it.where_
                let safeCls: String = it.safe ? " safe" : ""
                let time: String = tf.string(from: Date(timeIntervalSince1970: it.mtime))
                let badge: String = label[it.status] ?? ""
                body += "<div class=\"t s-\(it.status)\(safeCls)\" title=\"\(esc(tip))\">\(img)<div class=\"n\">\(esc(it.name))</div>"
                body += "<div class=\"m\">\(time) · \(Jobs.bytes(it.size))</div>"
                body += "<div class=\"b\">\(badge)</div></div>"
            }
            body += "</div>"
        }
        var counts = "<div class=\"counts\"><span class=\"c ssdhdd\">\(Jobs.num(both)) op SSD en HDD</span>"
        counts += "<span class=\"c hdd\">\(Jobs.num(hddOnly)) alleen HDD</span>"
        counts += "<span class=\"c ssd\">\(Jobs.num(ssdOnly.count)) alleen SSD</span>"
        if !mac.isEmpty { counts += "<span class=\"c mac\">\(Jobs.num(mac.count)) alleen op een Mac</span>" }
        counts += "<span class=\"c none\">\(Jobs.num(none.count)) nergens</span></div>"
        let note = none.isEmpty ? "" : "<p class=\"note\">Net gekopieerd? Steek de schijf in waar je naartoe kopieerde: de app werkt ze dan bij, en kies daarna Kaart controleren opnieuw in de menubalk.</p>"
        return """
        <!doctype html><html><head><meta charset="utf-8"><style>
        :root{color-scheme:dark}
        body{background:#0f1115;color:#e6e8eb;font:13px -apple-system,system-ui;margin:0;padding:22px 26px}
        h1{font-size:20px;margin:0 0 4px} .sub{color:#8b949e;margin-bottom:14px}
        .box{padding:12px 14px;border-radius:10px;margin-bottom:12px;font-size:14px}
        .box.ok{background:#12301f;color:#9be8c4}.box.mid{background:#2a2410;color:#ffd28a}.box.bad{background:#3a1714;color:#ffb4a8}.box.warn{background:#1c2128}
        .counts{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:10px}
        .c{padding:4px 9px;border-radius:6px;background:#1a1f26;border-left:3px solid #555}
        .c.ssdhdd{border-color:#3ecf8e}.c.hdd{border-color:#3ecf8e}.c.ssd{border-color:#5aa0ff}.c.mac{border-color:#c38bff}.c.none{border-color:#ff6b5a}
        .bar{display:flex;gap:6px;margin:6px 0 4px} button{background:#1c2128;color:#e6e8eb;border:1px solid #2f353d;border-radius:7px;padding:5px 11px;cursor:pointer}
        button.on{background:#f5a524;color:#111;border-color:#f5a524}
        h3{font-size:14px;margin:22px 0 8px} h3 span{color:#8b949e;font-weight:400;font-size:12px;margin-left:8px}
        .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:10px}
        .t{background:#161a20;border:1px solid #232830;border-radius:9px;overflow:hidden;font-size:11.5px}
        .t img,.noimg{width:100%;aspect-ratio:16/10;object-fit:cover;display:block;background:#0b0d10}
        .noimg{display:flex;align-items:center;justify-content:center;color:#5d6572}
        .n{padding:6px 8px 0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-weight:500}
        .m{padding:0 8px;color:#8b949e} .b{margin:5px 8px 8px;display:inline-block;padding:1px 6px;border-radius:5px;font-size:11px}
        .s-ssdhdd .b,.s-hdd .b{background:#12301f;color:#9be8c4}.s-ssd .b{background:#14243d;color:#9cc8ff}
        .s-mac .b{background:#2a1a3d;color:#d7b4ff}.s-none .b{background:#3a1714;color:#ffb4a8}
        .s-none{border-color:#5a2520}
        body.onlybad .t.safe{display:none}
        .note{color:#8b949e;margin-top:18px}
        </style></head><body>
        <h1>Kaart \(esc(name))</h1>
        <div class="sub">\(Jobs.num(total)) foto's, clips en geluid · \(Jobs.bytes(size)) · gecontroleerd in: \(esc(checked.isEmpty ? "geen catalogus bereikbaar" : checked.joined(separator: ", ")))</div>
        <div class="box \(cls)">\(esc(head))</div>
        \(counts)
        <div class="bar"><button class="on" id="all">Alles tonen</button><button id="bad">Alleen wat nog niet op een HDD staat</button><span id="prog" style="color:#8b949e;margin-left:10px"></span></div>
        \(body)
        \(note)
        <script>
        function setThumb(k, src){ var e=document.getElementById('i'+k); if(e){ var im=document.createElement('img'); im.src=src; e.replaceWith(im); } }
        document.getElementById('all').onclick=function(){document.body.classList.remove('onlybad');this.classList.add('on');document.getElementById('bad').classList.remove('on')};
        document.getElementById('bad').onclick=function(){document.body.classList.add('onlybad');this.classList.add('on');document.getElementById('all').classList.remove('on')};
        </script>
        </body></html>
        """
    }
}
