// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import AppKit
import CryptoKit

/// Bestanden van een kaart (of schijf) kopiëren: naar het klembord, een project of een eigen bestemming.
/// Er wordt nooit iets gewist of overschreven.
final class Offload {
    static let shared = Offload()
    private let queue = DispatchQueue(label: "be.fredraket.schijfcatalogus.offload", qos: .userInitiated)
    private var cancelFlag = false
    private(set) var status = ""

    /// Systeembestandjes van camera's: niet meekopiëren.
    static let junkExt: Set<String> = ["thm", "ctg", "ind", "bim", "cpi", "mpl", "bdm", "tdt", "tid", "lrv"]
    static let junkNames: Set<String> = ["MEDIAPRO.XML", "CUEUP.XML", "STATUS.BIN", "AVIN0001.BNP", "AVIN0001.INT"]

    /// Waar hangt een schijf met deze naam? (/Volumes/...)
    static func mount(_ name: String) -> URL? {
        // deze Mac zelf: de mappen staan in je thuismap (Desktop, Documents, ...)
        if let mac = Prefs.macName, name == mac { return FileManager.default.homeDirectoryForCurrentUser }
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey], options: []) ?? []
        return urls.first { Jobs.volumeName($0) == name } ?? urls.first { $0.lastPathComponent == name }
    }

    // MARK: berichten van de pagina

    func handle(_ msg: [String: Any]) {
        guard let cmd = msg["cmd"] as? String, let diskName = msg["disk"] as? String,
              let items = msg["items"] as? [[String: Any]] else { return }
        guard let root = Offload.mount(diskName) else {
            return alert("\(diskName) is niet aangesloten", "Sluit de kaart of schijf aan en probeer opnieuw.")
        }
        let urls: [URL] = items.compactMap { it in
            guard let p = it["path"] as? String else { return nil }
            return root.appendingPathComponent(String(p.drop(while: { $0 == "/" })))
        }
        if cmd == "reveal" {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
            return
        }
        if cmd == "copy" {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects(urls.map { $0 as NSURL })
            notify("Gekopieerd", "\(urls.count) items staan klaar. Plak ze in Finder met Cmd+V.")
            return
        }
        guard cmd == "offload", let target = msg["target"] as? [String: Any], let type = target["type"] as? String else { return }
        switch type {
        case "project":
            guard let dn = target["disk"] as? String, let path = target["path"] as? String, let vol = Offload.mount(dn) else {
                return alert("Schijf niet aangesloten", "Sluit de schijf van dit project aan.")
            }
            let proj = vol.appendingPathComponent(String(path.drop(while: { $0 == "/" })))
            let fm = FileManager.default
            var media = proj
            for m in ["02_MEDIA", "02_RAW_FOTOS"] where fm.fileExists(atPath: proj.appendingPathComponent(m).path) {
                media = proj.appendingPathComponent(m)
                break
            }
            run(urls, title: target["name"] as? String ?? proj.lastPathComponent, rescan: Offload.volumeRoot(vol), mhlRoot: media) { _ in media }
        case "new":
            guard let folder = target["folder"] as? String else { return }
            var vol: URL
            var rescan: URL?
            if target["pick"] as? Bool == true {
                // zelf een plek kiezen in Finder (ook op deze Mac)
                let p = NSOpenPanel()
                p.canChooseDirectories = true
                p.canChooseFiles = false
                p.canCreateDirectories = true
                p.prompt = "Hier maken"
                p.message = "Kies de map waarin het project \(folder) moet komen"
                if let last = UserDefaults.standard.string(forKey: "lastProjectDir") { p.directoryURL = URL(fileURLWithPath: last) }
                NSApp.activate(ignoringOtherApps: true)
                guard p.runModal() == .OK, let u = p.url else { return }
                UserDefaults.standard.set(u.path, forKey: "lastProjectDir")
                vol = u
                rescan = Offload.volumeRoot(u)
            } else {
                guard let dn = target["disk"] as? String, let v = Offload.mount(dn) else {
                    return alert("Schijf niet aangesloten", "Sluit de SSD aan.")
                }
                vol = v
                rescan = Offload.volumeRoot(v)
            }
            let ptype = target["ptype"] as? String ?? "video"
            // de pagina stuurt de mappen mee (ook voor eigen soorten); anders de mappen van deze Mac
            var tpl = Prefs.templates[ptype] ?? Prefs.templates["los"]!
            if let f = target["folders"] as? [String] {
                tpl = (f.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) }.filter { !$0.isEmpty && !$0.contains("..") },
                       (target["media"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ ")))
            }
            let proj = vol.appendingPathComponent(folder, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)
                for f in tpl.folders {
                    try FileManager.default.createDirectory(at: proj.appendingPathComponent(f), withIntermediateDirectories: true)
                }
            } catch {
                return alert("Project kon niet gemaakt worden", error.localizedDescription)
            }
            let media = tpl.media.isEmpty ? proj : proj.appendingPathComponent(tpl.media)
            try? FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
            run(urls, title: folder, rescan: rescan, mhlRoot: media) { _ in media }
        case "dest":
            guard let id = target["id"] as? String, let d = Prefs.dests.first(where: { $0.id == id }) else { return }
            let base = URL(fileURLWithPath: d.path, isDirectory: true)
            let name = (target["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            // per opnamedag een map: 260815_Italië (of alleen 260815)
            run(urls, title: d.name, rescan: Offload.volumeRoot(base), mhlRoot: base) { file in
                let day = Offload.yymmdd(file.mtime)
                return base.appendingPathComponent(name.isEmpty ? day : "\(day)_\(name)", isDirectory: true)
            }
        default:
            break
        }
    }

    /// Externe schijf (/Volumes/X) van een plek, of nil als het op de Mac zelf staat.
    static func volumeRoot(_ u: URL) -> URL? {
        let parts = u.standardizedFileURL.pathComponents
        guard parts.count >= 3, parts[1] == "Volumes" else { return nil }
        return URL(fileURLWithPath: "/Volumes/" + parts[2], isDirectory: true)
    }

    // MARK: kopiëren

    struct Source {
        let url: URL
        let isDir: Bool        // bv. een RED-clip (.RDC): als geheel kopiëren
        let size: Int64
        let mtime: Date
        var mtimeSec: Double { mtime.timeIntervalSince1970 }
    }

    /// De selectie uitpakken tot losse bestanden (mappen worden doorlopen, pakketten zoals .RDC blijven heel).
    static func expand(_ urls: [URL]) -> [Source] {
        var out: [Source] = []
        let fm = FileManager.default
        func add(_ u: URL) {
            let name = u.lastPathComponent
            if Indexer.skip.contains(name) || name.hasPrefix("._") || junkNames.contains(name.uppercased()) { return }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: u.path, isDirectory: &isDir) else { return }
            let mtime = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            if isDir.boolValue {
                if Indexer.isBundle(name) {
                    out.append(Source(url: u, isDir: true, size: Indexer.bundleSize(u), mtime: mtime))
                    return
                }
                if CardCheck.systemDirs.contains(name.uppercased()) { return }
                let kids = (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []
                for k in kids.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) { add(k) }
            } else {
                if junkExt.contains(Indexer.ext(name)) { return }
                let size = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                out.append(Source(url: u, isDir: false, size: size, mtime: mtime))
            }
        }
        for u in urls { add(u) }
        return out
    }

    static func yymmdd(_ t: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyMMdd"
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    struct Hashed { let rel: String; let size: Int64; let mtime: Date; let md5: String }

    private func run(_ urls: [URL], title: String, rescan: URL?, mhlRoot: URL, destFor: @escaping (FileInfo) -> URL) {
        cancelFlag = false
        let win: CopyProgressWindow = Thread.isMainThread ? CopyProgressWindow.open(title: title)
            : DispatchQueue.main.sync { CopyProgressWindow.open(title: title) }
        queue.async {
            let srcs = Offload.expand(urls)
            if srcs.isEmpty {
                DispatchQueue.main.async { win.close() }
                return self.alert("Niets te kopiëren", "In de selectie staan geen bestanden (systeembestandjes van de camera worden overgeslagen).")
            }
            let total = srcs.reduce(Int64(0)) { $0 + $1.size }
            let firstDest = destFor(FileInfo(mtime: srcs[0].mtimeSec))
            try? FileManager.default.createDirectory(at: firstDest, withIntermediateDirectories: true)
            if let free = Jobs.freeSpace(firstDest), free > 0, free < total {
                DispatchQueue.main.async { win.close() }
                return self.alert("Te weinig plaats", "Er is \(Jobs.bytes(free)) vrij, maar je selectie is \(Jobs.bytes(total)).")
            }
            appLog("Kopiëren naar \(title): \(srcs.count) items, \(Jobs.bytes(total))")
            let fm = FileManager.default
            let stamp: String = {
                let f = DateFormatter()
                f.dateFormat = "yyMMdd_HHmm"
                return f.string(from: Date())
            }()
            var copied = 0, skipped = 0, conflicts = 0, failed: [String] = []
            var hashes: [Hashed] = []
            var okSources: [URL] = []          // bronbestanden die nu veilig op de bestemming staan
            var done: Int64 = 0            // bytes gekopieerd + gecontroleerd (telt dus dubbel)
            let work = max(total * 2, 1)
            let t0 = Date()
            var dirsUsed = Set<String>()
            var lastUI = Date.distantPast
            let report: (String, String, Int64, Int64) -> Void = { phase, file, fileDone, fileSize in
                if Date().timeIntervalSince(lastUI) < 0.2 { return }
                lastUI = Date()
                let el = Date().timeIntervalSince(t0)
                let speed = el > 1 ? Double(done) / el : 0
                let left = speed > 0 ? Double(work - done) / speed : 0
                DispatchQueue.main.async {
                    win.update(phase: phase, file: file, total: Double(done) / Double(work),
                               fileFrac: fileSize > 0 ? Double(fileDone) / Double(fileSize) : 1,
                               detail: "\(copied + skipped) van \(srcs.count) · \(Jobs.bytes(done / 2)) van \(Jobs.bytes(total))"
                                   + (speed > 0 ? " · \(Jobs.bytes(Int64(speed / 2)))/s · nog \(Offload.duration(left))" : ""))
                }
                self.setStatus("Kopiëren naar \(title): \(Int(Double(done) / Double(work) * 100))%")
            }
            for s in srcs {
                if self.cancelFlag || win.stopped { break }
                var dir = destFor(FileInfo(mtime: s.mtimeSec))
                do {
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    var dst = dir.appendingPathComponent(s.url.lastPathComponent)
                    if fm.fileExists(atPath: dst.path) {
                        if Offload.same(dst, s) { skipped += 1; done += s.size * 2; okSources.append(s.url); continue }
                        // zelfde naam, ander bestand: in een submapje met datum en uur, nooit overschrijven
                        dir = dir.appendingPathComponent(stamp, isDirectory: true)
                        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                        dst = dir.appendingPathComponent(s.url.lastPathComponent)
                        if fm.fileExists(atPath: dst.path) {
                            if Offload.same(dst, s) { skipped += 1; done += s.size * 2; okSources.append(s.url); continue }
                            failed.append(s.url.lastPathComponent)
                            continue
                        }
                        conflicts += 1
                    }
                    dirsUsed.insert(dir.path)
                    // bestanden (ook die in een RED-map) één voor één kopiëren
                    var parts: [(URL, URL)] = []
                    if s.isDir {
                        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
                        if let en = fm.enumerator(at: s.url, includingPropertiesForKeys: [.isDirectoryKey]) {
                            for case let f as URL in en {
                                let rel = String(f.path.dropFirst(s.url.path.count + 1))
                                if (try? f.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                                    try fm.createDirectory(at: dst.appendingPathComponent(rel), withIntermediateDirectories: true)
                                } else if !f.lastPathComponent.hasPrefix("._") {
                                    parts.append((f, dst.appendingPathComponent(rel)))
                                }
                            }
                        }
                    } else {
                        parts = [(s.url, dst)]
                    }
                    for (from, to) in parts {
                        if self.cancelFlag || win.stopped { throw CancelledError() }
                        let size = Int64((try? from.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                        let md5 = try Offload.copyVerified(from, to, onBytes: { n, phase, fileDone in
                            done += Int64(n)
                            report(phase, from.lastPathComponent, fileDone, size)
                        }, cancelled: { self.cancelFlag || win.stopped })
                        let rel = String(to.path.dropFirst(mhlRoot.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        let m = (try? from.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                        hashes.append(Hashed(rel: rel, size: size, mtime: m, md5: md5))
                        okSources.append(from)
                    }
                    copied += 1
                } catch is CancelledError {
                    break
                } catch {
                    failed.append(s.url.lastPathComponent)
                    appLog("Kopiëren mislukt: \(s.url.path): \(error)")
                }
            }
            if !hashes.isEmpty { Offload.writeMHL(hashes, root: mhlRoot, title: title) }
            self.setStatus("")
            let stopped = self.cancelFlag || win.stopped
            appLog("Kopiëren naar \(title) klaar: \(copied) gekopieerd, \(skipped) al aanwezig, \(conflicts) dubbele naam, \(failed.count) mislukt\(stopped ? " (gestopt)" : "")")
            var text = "\(copied) gekopieerd en gecontroleerd (controlegetal)"
            if skipped > 0 { text += ", \(skipped) stonden er al" }
            if conflicts > 0 { text += ", \(conflicts) met dezelfde naam maar een ander bestand (in submap \(stamp))" }
            if !failed.isEmpty { text += ". MISLUKT: \(failed.prefix(10).joined(separator: ", "))\(failed.count > 10 ? " …" : "")" }
            if stopped { text = "Gestopt. " + text }
            self.notify("Kopiëren naar \(title) klaar", text)
            DispatchQueue.main.async {
                win.finish(ok: failed.isEmpty && !stopped, text: text, folder: dirsUsed.sorted().first)
                // meteen tonen dat deze bestanden nu ook ergens anders staan (de echte gegevens volgen na het inlezen)
                if let first = okSources.first, let root = Offload.volumeRoot(first) {
                    let rels = okSources.map { "/" + String($0.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
                    if let d = try? JSONSerialization.data(withJSONObject: [Jobs.volumeName(root), rels]), let js = String(data: d, encoding: .utf8) {
                        (NSApp.delegate as? AppDelegate)?.main.runJS("if(window.markCopied) markCopied.apply(null, \(js));")
                    }
                }
                if let v = rescan { Jobs.shared.volume(v, manual: true) } else { Jobs.shared.indexMac(manual: true) }
            }
        }
    }

    /// Kopiëren met controlegetal (MD5): tijdens het schrijven berekend, daarna de kopie opnieuw van de schijf
    /// gelezen (zonder cache) en vergeleken. Pas als alles klopt, krijgt het bestand zijn echte naam.
    static func copyVerified(_ from: URL, _ to: URL, onBytes: (Int, String, Int64) -> Void, cancelled: () -> Bool) throws -> String {
        let tmp = to.deletingLastPathComponent().appendingPathComponent("." + to.lastPathComponent + ".kopie")
        let fm = FileManager.default
        try? fm.removeItem(at: tmp)
        guard fm.createFile(atPath: tmp.path, contents: nil) else { throw APIError(message: "Kan niet schrijven in \(tmp.deletingLastPathComponent().path)") }
        let input = try FileHandle(forReadingFrom: from)
        let output = try FileHandle(forWritingTo: tmp)
        _ = fcntl(input.fileDescriptor, F_NOCACHE, 1)
        _ = fcntl(output.fileDescriptor, F_NOCACHE, 1)
        var h1 = Insecure.MD5()
        var fileDone: Int64 = 0
        do {
            while true {
                if cancelled() { throw CancelledError() }
                let data = try autoreleasepool { () throws -> Data in try input.read(upToCount: 8 << 20) ?? Data() }
                if data.isEmpty { break }
                h1.update(data: data)
                try output.write(contentsOf: data)
                fileDone += Int64(data.count)
                onBytes(data.count, "Kopiëren", fileDone)
            }
            try output.synchronize()
            try output.close()
            try input.close()
        } catch {
            try? output.close()
            try? input.close()
            try? fm.removeItem(at: tmp)
            throw error
        }
        // controle: de kopie opnieuw lezen, rechtstreeks van de schijf
        let check = try FileHandle(forReadingFrom: tmp)
        _ = fcntl(check.fileDescriptor, F_NOCACHE, 1)
        var h2 = Insecure.MD5()
        var vDone: Int64 = 0
        while true {
            if cancelled() { try? check.close(); try? fm.removeItem(at: tmp); throw CancelledError() }
            let data = try autoreleasepool { () throws -> Data in try check.read(upToCount: 8 << 20) ?? Data() }
            if data.isEmpty { break }
            h2.update(data: data)
            vDone += Int64(data.count)
            onBytes(data.count, "Controleren", vDone)
        }
        try? check.close()
        let a = h1.finalize().map { String(format: "%02x", $0) }.joined()
        let b = h2.finalize().map { String(format: "%02x", $0) }.joined()
        guard a == b else {
            try? fm.removeItem(at: tmp)
            throw APIError(message: "Controle mislukt voor \(from.lastPathComponent): de kopie is niet gelijk aan het origineel")
        }
        if let m = (try? from.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
            try? fm.setAttributes([.modificationDate: m], ofItemAtPath: tmp.path)
        }
        try fm.moveItem(at: tmp, to: to)
        return a
    }

    /// Rapport met de controlegetallen (MHL 1.1, leesbaar voor o.a. Silverstack en ShotPut).
    static func writeMHL(_ items: [Hashed], root: URL, title: String) {
        let iso = ISO8601DateFormatter()
        let esc: (String) -> String = { $0.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        var x = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<hashlist version=\"1.1\">\n"
        x += "  <creatorinfo>\n    <name>\(esc(Prefs.userName ?? ""))</name>\n    <hostname>\(esc(Host.current().localizedName ?? ""))</hostname>\n"
        x += "    <tool>Free Space \(appVersion)</tool>\n    <startdate>\(iso.string(from: Date()))</startdate>\n"
        x += "    <finishdate>\(iso.string(from: Date()))</finishdate>\n  </creatorinfo>\n"
        for h in items {
            x += "  <hash>\n    <file>\(esc(h.rel))</file>\n    <size>\(h.size)</size>\n"
            x += "    <lastmodificationdate>\(iso.string(from: h.mtime))</lastmodificationdate>\n"
            x += "    <md5>\(h.md5)</md5>\n    <hashdate>\(iso.string(from: Date()))</hashdate>\n  </hash>\n"
        }
        x += "</hashlist>\n"
        let f = DateFormatter()
        f.dateFormat = "yyMMdd_HHmmss"
        let url = root.appendingPathComponent("FreeSpace_\(f.string(from: Date())).mhl")
        try? x.data(using: .utf8)?.write(to: url)
        appLog("MHL-rapport: \(url.path)")
    }

    static func duration(_ s: Double) -> String {
        if s < 60 { return "\(Int(s)) s" }
        if s < 3600 { return "\(Int(s / 60)) min" }
        return "\(Int(s / 3600)) u \(Int(s.truncatingRemainder(dividingBy: 3600) / 60)) min"
    }

    struct FileInfo { let mtime: Double }

    /// Zelfde bestand: zelfde grootte en (bijna) dezelfde datum.
    static func same(_ dst: URL, _ s: Source) -> Bool {
        let size: Int64 = s.isDir ? Indexer.bundleSize(dst) : Int64((try? dst.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1)
        let m = (try? dst.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        return size == s.size && abs(m - s.mtimeSec) < 3
    }

    func cancel() { cancelFlag = true }

    private func setStatus(_ s: String) {
        DispatchQueue.main.async {
            self.status = s
            NotificationCenter.default.post(name: .jobsChanged, object: nil)
        }
    }

    private func alert(_ t: String, _ x: String) {
        DispatchQueue.main.async {
            let a = NSAlert()
            a.messageText = t
            a.informativeText = x
            a.runModal()
        }
    }

    private func notify(_ title: String, _ body: String) {
        Jobs.shared.notifyPublic(title, body)
    }
}
