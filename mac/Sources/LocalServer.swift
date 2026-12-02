// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import Foundation

/// Start de catalogus-server (dezelfde als in de add-on) op deze Mac, met de kopie van een catalogus.
/// Alleen bereikbaar op deze Mac (127.0.0.1). Wijzigingen gaan in een wachtrij voor Home Assistant.
final class LocalServer {
    static let shared = LocalServer()
    private var process: Process?
    private(set) var runningID: String?
    private(set) var port: Int = 0

    var serverDir: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("server", isDirectory: true)
    }

    /// Een kaart wordt getoond vanuit de kopie: dan de kopie niet vervangen door een nieuwe sync.
    var pinned = false

    /// De kopie draait al voor deze catalogus? Dan haar adres.
    func url(for id: String) -> URL? {
        guard runningID == id, process?.isRunning == true else { return nil }
        return URL(string: "http://127.0.0.1:\(port)/")
    }

    /// Zorgen dat de kopie van deze catalogus draait (voor kaarten, ook als Home Assistant bereikbaar is).
    func ensure(_ c: Catalog, done: @escaping (URL?) -> Void) {
        if let u = url(for: c.id) { return done(u) }
        start(c) { u, _ in done(u) }
    }

    /// Welke Python: de Python die in de app meekomt (download van GitHub), anders die van de Command Line Tools.
    static let python: URL = {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        if let res = Bundle.main.resourceURL {
            let dir = res.appendingPathComponent("python/\(arch)")
            let bin = dir.appendingPathComponent("bin/python3")
            if FileManager.default.isExecutableFile(atPath: bin.path) {
                // een gedownloade app: macOS mag de meegeleverde Python niet tegenhouden
                let x = Process()
                x.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                x.arguments = ["-dr", "com.apple.quarantine", dir.path]
                x.standardError = FileHandle.nullDevice
                try? x.run()
                x.waitUntilExit()
                return bin
            }
        }
        return URL(fileURLWithPath: "/usr/bin/python3")
    }()

    /// Werkt Python op deze Mac? (meegeleverd in de app, of van de Command Line Tools van Apple)
    static func pythonWorks() -> Bool {
        let p = Process()
        p.executableURL = LocalServer.python
        p.arguments = ["-c", "import sqlite3"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Start (of herstart) de server voor deze catalogus. `done` krijgt de URL, of nil bij een fout.
    func start(_ c: Catalog, done: @escaping (URL?, String?) -> Void) {
        stop()
        let store = CatalogStore.shared
        guard store.hasLocalCopy(c.id) else { return done(nil, "Er staat nog geen kopie op deze Mac.") }
        guard let dir = serverDir, FileManager.default.fileExists(atPath: dir.appendingPathComponent("server.py").path) else {
            return done(nil, "De serverbestanden ontbreken in de app.")
        }
        let p = Process()
        p.executableURL = LocalServer.python
        p.arguments = ["-u", dir.appendingPathComponent("server.py").path, "--no-browser", "--no-local-index"]
        p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["CATALOG_DB"] = store.localDB(for: c.id).path
        env["CATALOG_READONLY"] = "1"
        env["CATALOG_LOCAL"] = "1"            // werkkopie: wijzigingen mogen, ze gaan in de wachtrij
        env["CATALOG_SHARE"] = store.folder(for: c.id).path
        env["PORT"] = String(c.localPort)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        // miniaturen die hier ontbreken, ophalen bij Home Assistant (en alleen bewaren als dat aan staat)
        if let b = c.baseURL { env["CATALOG_REMOTE"] = b.absoluteString }
        env["CATALOG_THUMB_CACHE"] = Prefs.offlineThumbs ? "1" : "0"
        p.environment = env
        let logURL = store.folder(for: c.id).appendingPathComponent("server.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let h = try? FileHandle(forWritingTo: logURL) {
            p.standardOutput = h
            p.standardError = h
        }
        do { try p.run() } catch {
            return done(nil, "Kon de kopie niet openen: \(error.localizedDescription)")
        }
        process = p
        runningID = c.id
        port = c.localPort
        let url = URL(string: "http://127.0.0.1:\(c.localPort)/")!
        // wachten tot de server antwoordt (max. ca. 15 s)
        waitUntilUp(url.appendingPathComponent("api/status"), tries: 60) { ok in
            DispatchQueue.main.async {
                if ok { done(url, nil) } else {
                    let log = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
                    done(nil, "De kopie start niet op.\n\n" + String(log.suffix(600)))
                }
            }
        }
    }

    private func waitUntilUp(_ url: URL, tries: Int, done: @escaping (Bool) -> Void) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 1
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200 { return done(true) }
            if tries <= 0 || self.process?.isRunning != true { return done(false) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) {
                self.waitUntilUp(url, tries: tries - 1, done: done)
            }
        }.resume()
    }

    func stop() {
        pinned = false
        if let p = process, p.isRunning {
            p.terminate()
            p.waitUntilExit()
        }
        process = nil
        runningID = nil
    }
}

/// Voor een catalogus die alleen live werkt: de pagina komt uit de app zelf (altijd de nieuwste),
/// en alles onder /api gaat door naar Home Assistant. Zo maakt het niet uit welke versie daar staat.
final class ProxyServer {
    static let shared = ProxyServer()
    private var process: Process?
    private(set) var runningID: String?

    func url(for id: String) -> URL? {
        guard runningID == id, process?.isRunning == true, let c = CatalogStore.shared.catalogs.first(where: { $0.id == id }) else { return nil }
        return URL(string: "http://127.0.0.1:\(c.localPort + 1000)/")
    }

    func start(_ c: Catalog, done: @escaping (URL?) -> Void) {
        if let u = url(for: c.id) { return done(u) }
        stop()
        guard let base = c.baseURL, let dir = LocalServer.shared.serverDir,
              FileManager.default.fileExists(atPath: dir.appendingPathComponent("server.py").path) else { return done(nil) }
        let store = CatalogStore.shared
        let folder = store.folder(for: c.id).appendingPathComponent("doorgeefluik", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = LocalServer.python
        p.arguments = ["-u", dir.appendingPathComponent("server.py").path, "--no-browser", "--no-local-index"]
        p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["CATALOG_DB"] = folder.appendingPathComponent("leeg.db").path
        env["CATALOG_READONLY"] = "1"
        env["CATALOG_PROXY"] = base.absoluteString
        env["CATALOG_SHARE"] = folder.path
        env["PORT"] = String(c.localPort + 1000)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        p.environment = env
        let logURL = folder.appendingPathComponent("server.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let h = try? FileHandle(forWritingTo: logURL) { p.standardOutput = h; p.standardError = h }
        do { try p.run() } catch { return done(nil) }
        process = p
        runningID = c.id
        let url = URL(string: "http://127.0.0.1:\(c.localPort + 1000)/")!
        wait(url, tries: 60) { ok in DispatchQueue.main.async { done(ok ? url : nil) } }
    }

    private func wait(_ url: URL, tries: Int, done: @escaping (Bool) -> Void) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 1
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200 { return done(true) }
            if tries <= 0 || self.process?.isRunning != true { return done(false) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) { self.wait(url, tries: tries - 1, done: done) }
        }.resume()
    }

    func stop() {
        if let p = process, p.isRunning { p.terminate(); p.waitUntilExit() }
        process = nil
        runningID = nil
    }
}


/// Catalogi die alleen op deze Mac bestaan: elk krijgt een eigen catalogus-server op deze Mac,
/// die blijft draaien zolang de app open is (zodat indexeren ook werkt als een andere catalogus open staat).
final class OwnServer {
    static let shared = OwnServer()
    private var procs: [String: Process] = [:]

    func url(for c: Catalog) -> URL? {
        guard c.isLocalOnly, procs[c.id]?.isRunning == true else { return nil }
        return c.baseURL
    }

    func startAll() {
        for c in CatalogStore.shared.catalogs where c.isLocalOnly { ensure(c) { _ in } }
    }

    func ensure(_ c: Catalog, done: @escaping (URL?) -> Void) {
        if let u = url(for: c) { return done(u) }
        guard c.isLocalOnly, let base = c.baseURL, let dir = LocalServer.shared.serverDir,
              FileManager.default.fileExists(atPath: dir.appendingPathComponent("server.py").path) else { return done(nil) }
        let folder = CatalogStore.shared.folder(for: c.id)
        let share = folder.appendingPathComponent("bestanden", isDirectory: true)
        try? FileManager.default.createDirectory(at: share, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = LocalServer.python
        p.arguments = ["-u", dir.appendingPathComponent("server.py").path, "--no-browser", "--no-local-index"]
        p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["CATALOG_DB"] = folder.appendingPathComponent("eigen.db").path
        env["CATALOG_SHARE"] = share.path
        env["CATALOG_BIND"] = "local"            // alleen bereikbaar op deze Mac
        env["PORT"] = String(c.localPort + 2000)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        p.environment = env
        let logURL = folder.appendingPathComponent("eigen-server.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let h = try? FileHandle(forWritingTo: logURL) { p.standardOutput = h; p.standardError = h }
        do { try p.run() } catch { return done(nil) }
        procs[c.id] = p
        appLog("\(c.name): eigen catalogus op deze Mac gestart")
        wait(base.appendingPathComponent("api/status"), tries: 80) { ok in DispatchQueue.main.async { done(ok ? base : nil) } }
    }

    private func wait(_ url: URL, tries: Int, done: @escaping (Bool) -> Void) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 1
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200 { return done(true) }
            if tries <= 0 { return done(false) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) { self.wait(url, tries: tries - 1, done: done) }
        }.resume()
    }

    func stop(_ id: String) {
        if let p = procs[id], p.isRunning { p.terminate(); p.waitUntilExit() }
        procs.removeValue(forKey: id)
    }

    func stopAll() { for id in Array(procs.keys) { stop(id) } }
}
