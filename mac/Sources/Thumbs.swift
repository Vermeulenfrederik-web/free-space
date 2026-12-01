// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import Cocoa
import QuickLookThumbnailing

/// Miniaturen maken voor een aangesloten schijf (SSD, HDD).
/// Eén beeld per clip of foto. Alleen voor bestanden die in de catalogus nog geen miniatuur hebben.
/// Draait rustig op de achtergrond, los van het indexeren.
final class ThumbJobs {
    static let shared = ThumbJobs()
    private let queue = DispatchQueue(label: "miniaturen", qos: .utility)
    /// naam -> (bezig, procent). Alleen op de hoofdthread lezen/schrijven.
    private(set) var running: [String: Int] = [:]
    private var waiting: Set<String> = []
    private var stopRequested: Set<String> = []
    private let lock = NSLock()

    /// Mappen waar geen eigen opnames in zitten (bibliotheken van programma's).
    static let skipBundles = [".fcpbundle", ".lrdata", ".photoslibrary", ".app", ".lrlibrary", ".dvr", ".cosessiondb"]

    // MARK: status voor de pagina en het menu

    /// Stand per schijf: "run" met procent, of "done" als de laatste keer alles af was.
    func pageState() -> [String: [String: Any]] {
        var out: [String: [String: Any]] = [:]
        for u in Jobs.mountedDisks() {
            let n = Jobs.volumeName(u)
            if let p = running[n] { out[n] = ["state": "run", "pct": p] }
            else if waiting.contains(n) { out[n] = ["state": "wait", "pct": 0] }
            else if Prefs.thumbsDone(n) { out[n] = ["state": "done"] }
        }
        return out
    }

    func isBusy(_ name: String) -> Bool { running[name] != nil || waiting.contains(name) }

    // MARK: starten en stoppen (vanaf de hoofdthread)

    func start(_ name: String) {
        guard let url = Jobs.mountedDisks().first(where: { Jobs.volumeName($0) == name }) else { return }
        start(url, name: name)
    }

    func start(_ url: URL, name: String) {
        if isBusy(name) { return }
        waiting.insert(name)
        stopRequested.remove(name)
        changed()
        queue.async { self.run(url, name: name) }
    }

    func stop(_ name: String) {
        lock.lock(); stopRequested.insert(name); lock.unlock()
        waiting.remove(name)
        changed()
    }

    private func shouldStop(_ name: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return stopRequested.contains(name)
    }

    private func changed() {
        NotificationCenter.default.post(name: .jobsChanged, object: nil)
    }

    private func set(_ name: String, pct: Int?) {
        DispatchQueue.main.async {
            if let p = pct { self.running[name] = p; self.waiting.remove(name) } else { self.running.removeValue(forKey: name) }
            self.changed()
        }
    }

    // MARK: het werk

    /// Waar de miniaturen heen gaan: Home Assistant (als bereikbaar) en de kopie op deze Mac (als die draait).
    private func targets(for name: String) -> (check: URL?, upload: [URL]) {
        let store = CatalogStore.shared
        var cat: Catalog? = nil
        if let id = Prefs.disk(name)?.catalogID { cat = store.catalogs.first { $0.id == id } }
        if cat == nil { cat = DispatchQueue.main.sync { store.selected } }
        guard let c = cat else { return (nil, []) }
        var up: [URL] = []
        var check: URL? = nil
        if let b = c.baseURL, API.reachable(b) { up.append(b); check = b }
        if let l = DispatchQueue.main.sync(execute: { LocalServer.shared.url(for: c.id) }) {
            up.append(l)
            if check == nil { check = l }
        }
        return (check, up)
    }

    private func run(_ url: URL, name: String) {
        if shouldStop(name) { DispatchQueue.main.async { self.waiting.remove(name); self.changed() }; return }
        set(name, pct: 0)
        defer { set(name, pct: nil) }
        let t = targets(for: name)
        guard let checkBase = t.check, !t.upload.isEmpty else {
            appLog("Miniaturen \(name): geen catalogus bereikbaar, overgeslagen")
            return
        }
        appLog("Miniaturen \(name): gestart")
        // 1. schijf lezen (namen en groottes), alleen foto's en video's
        guard let entries = try? Indexer.scan(url, progress: { _, _, _ in }, cancelled: { self.shouldStop(name) }) else {
            appLog("Miniaturen \(name): schijf lezen mislukt of gestopt")
            return
        }
        let items = CardCheck.mediaItems(url, entries: entries).filter { it in
            let low = it.rel.lowercased()
            return !ThumbJobs.skipBundles.contains(where: { low.contains($0 + "/") }) && it.kind != "audio"
        }
        let key = { (it: CardCheck.Item) in "\(it.name.lowercased())|\(it.size)" }
        // 2. welke heeft de catalogus al?
        var have = Set<String>()
        var i = 0
        while i < items.count {
            if shouldStop(name) { return }
            let keys = Array(Set(items[i..<min(i + 500, items.count)].map(key)))
            if let r = try? API.post(checkBase, "api/thumbs_have", ["keys": keys]), let h = r["have"] as? [String] { have.formUnion(h) }
            i += 500
        }
        var seen = Set<String>()
        let todo = items.filter { let k = key($0); if have.contains(k) || seen.contains(k) { return false }; seen.insert(k); return true }
        let total = items.count
        let already = total - todo.count
        appLog("Miniaturen \(name): \(total) foto's/clips, \(already) hebben er al een, \(todo.count) te maken")
        // 3. maken en doorsturen
        var batch: [[String: Any]] = []
        var made = 0, failed = 0
        let flush = {
            guard !batch.isEmpty else { return }
            for b in t.upload { _ = try? API.post(b, "api/thumb_upload", ["items": batch]) }
            batch = []
        }
        for (n, it) in todo.enumerated() {
            if shouldStop(name) { flush(); appLog("Miniaturen \(name): gestopt na \(made)"); return }
            if n % 50 == 0 && !FileManager.default.fileExists(atPath: url.path) {
                flush(); appLog("Miniaturen \(name): schijf niet meer aangesloten, gestopt na \(made)"); return
            }
            if let d = autoreleasepool(invoking: { CardCheck.thumbnail(root: url, item: it) }) {
                batch.append(["k": key(it), "d": d.base64EncodedString()])
                made += 1
            } else {
                failed += 1
            }
            if batch.count >= 40 { flush() }
            if n % 20 == 0 {
                set(name, pct: total == 0 ? 100 : Int(Double(already + n) / Double(total) * 100))
            }
        }
        flush()
        Prefs.setThumbsDone(name, true)
        appLog("Miniaturen \(name): klaar, \(made) gemaakt, \(failed) lukten niet (bv. formaat dat de Finder ook niet kan tonen)")
    }
}

extension CardCheck {
    /// Wat de Finder als miniatuur toont (Quick Look): RAW, HEIC, ProRes, PSD, en BRAW/R3D als die software erop staat.
    static func quickLook(_ url: URL) -> Data? {
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 240, height: 240), scale: 1, representationTypes: .thumbnail)
        let sem = DispatchSemaphore(value: 0)
        var out: Data? = nil
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
            if let cg = rep?.cgImage { out = jpeg(cg) }
            sem.signal()
        }
        if sem.wait(timeout: .now() + 20) == .timedOut { return nil }
        return out
    }
}

/// Sterren en beveiliging uit de camera (zoals Lightroom ze leest).
/// Canon, Sony en Nikon schrijven de sterren als XMP (xmp:Rating) vooraan in het bestand.
enum CameraRating {
    static let photoExt: Set<String> = ["cr3", "cr2", "crw", "jpg", "jpeg", "heic", "hif", "arw", "nef", "nrw", "raf", "orf", "rw2", "dng"]
    private static let rx = try! NSRegularExpression(pattern: "xmp:Rating(?:>|=\"|='|\\s*=\\s*\")\\s*(-?[0-9])")

    /// (sterren, beveiligd). Sterren: -1 = afgekeurd, 0 = geen.
    static func read(_ url: URL) -> (Int, Bool) {
        let locked = !FileManager.default.isWritableFile(atPath: url.path)
            || ((try? url.resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable) ?? false) == true
        guard let h = try? FileHandle(forReadingFrom: url) else { return (0, locked) }
        defer { try? h.close() }
        // eerst 128 KB (bij de R6 staat het binnen 50 KB), anders tot 2 MB
        var data = Data()
        for step in [128 * 1024, 1920 * 1024] {
            guard let more = try? h.read(upToCount: step), !more.isEmpty else { break }
            data.append(more)
            let s = String(decoding: data, as: UTF8.self)
            if let m = rx.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
               let r = Range(m.range(at: 1), in: s), let v = Int(s[r]) {
                return (v, locked)
            }
        }
        return (0, locked)
    }

    /// Alle foto's van een kaart lezen en de sterren naar de catalogus(sen) sturen.
    static func send(_ root: URL, entries: [Entry], to targets: [URL], cancelled: () -> Bool) {
        var rows: [[Any]] = []
        var stars = 0, locks = 0
        for e in entries where !e.isDir {
            if cancelled() { return }
            let ext = (e.name as NSString).pathExtension.lowercased()
            let isVideo = CardCheck.videoExt.contains(ext)
            guard photoExt.contains(ext) || isVideo else { continue }
            let url = root.appendingPathComponent(String(e.rel.drop(while: { $0 == "/" })))
            let (r, l): (Int, Bool) = isVideo
                ? (0, !FileManager.default.isWritableFile(atPath: url.path))       // video: alleen het sleuteltje
                : autoreleasepool { read(url) }
            if r != 0 || l {
                rows.append([e.name, e.size, r, l])
                if r > 0 { stars += 1 }
                if l { locks += 1 }
            }
        }
        appLog("Kaart \(root.lastPathComponent): \(stars) foto's met sterren, \(locks) beveiligd")
        guard !rows.isEmpty else { return }
        for t in targets { _ = try? API.post(t, "api/ratings", ["items": rows]) }
    }
}
