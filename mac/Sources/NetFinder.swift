// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import Foundation
import Darwin

/// Free Space zoeken op het netwerk: Home Assistant op zijn gewone naam, en elk adres in het eigen netwerk op poort 8099.
/// Handig als Home Assistant een ander IP-adres kreeg.
enum NetFinder {
    // MARK: eigen netwerk

    /// IPv4-adres en netmasker van de netwerkkaarten van deze Mac (wifi en kabel).
    static func localSubnets() -> [(ip: UInt32, mask: UInt32)] {
        var out: [(ip: UInt32, mask: UInt32)] = []
        var ifap: UnsafeMutablePointer<ifaddrs>? = nil
        guard getifaddrs(&ifap) == 0 else { return [] }
        defer { freeifaddrs(ifap) }
        var p = ifap
        while let i = p {
            defer { p = i.pointee.ifa_next }
            let flags = Int32(bitPattern: i.pointee.ifa_flags)
            guard let a = i.pointee.ifa_addr, let m = i.pointee.ifa_netmask,
                  a.pointee.sa_family == UInt8(AF_INET),
                  (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: i.pointee.ifa_name)
            guard name.hasPrefix("en") else { continue }
            let ip = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = m.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            out.append((ip: ip, mask: mask))
        }
        return out
    }

    static func ipString(_ v: UInt32) -> String {
        "\((v >> 24) & 255).\((v >> 16) & 255).\((v >> 8) & 255).\(v & 255)"
    }

    /// Alle adressen in het eigen netwerk (bij een groot netwerk: de 254 adressen rond het eigen adres).
    static func hostsToScan() -> [String] {
        var hosts: [String] = []
        for (ip, mask) in localSubnets() {
            let m: UInt32 = mask < 0xFFFF_FF00 ? 0xFFFF_FF00 : mask
            let net = ip & m
            let n = ~m
            guard n > 1 else { continue }
            for k in 1..<n {
                let h = net | k
                if h != ip { hosts.append(ipString(h)) }
            }
        }
        return hosts
    }

    // MARK: kijken wat er op een adres staat

    /// Staat er Free Space op dit adres? Dan: naam, schijven en vaste naam van de catalogus.
    static func check(_ base: URL, timeout: TimeInterval) -> [String: Any]? {
        guard let st = try? API.get(base, "api/status", timeout: timeout) else { return nil }
        // Free Space (of de oudere Schijfcatalogus) geeft altijd een versie en een lijst gebruikers terug
        guard st["version"] != nil, st["users"] != nil else { return nil }
        var r: [String: Any] = ["ok": true, "url": base.absoluteString, "catalog_id": st["catalog_id"] as? String ?? ""]
        if let v = st["version"] { r["version"] = v }
        if let d = try? API.get(base, "api/disks", timeout: 8), let l = d["list"] as? [[String: Any]] {
            r["disks"] = l.count
            r["disk_names"] = l.compactMap { $0["name"] as? String }
        }
        r["team"] = (try? API.get(base, "api/team", timeout: 4)) ?? ["configured": false]
        return r
    }

    /// Het hele netwerk afzoeken. Duurt hoogstens een halve minuut.
    static func search(extra: [String] = []) -> [[String: Any]] {
        var bases: [URL] = []
        // Home Assistant meldt zich zelf op het netwerk (Bonjour), ook als hij in een ander deel van het netwerk zit
        let bonjour = BonjourFinder().find(type: "_home-assistant._tcp.", timeout: 3)
        for s in extra + bonjour + ["homeassistant.local", "homeassistant"] { bases += Welcome.candidates(s) }
        for h in hostsToScan() { if let u = URL(string: "http://\(h):8099") { bases.append(u) } }
        var seen = Set<String>()
        bases = bases.filter { seen.insert($0.absoluteString).inserted }

        var results: [[String: Any]] = []
        let lock = NSLock()
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 48
        for b in bases {
            q.addOperation {
                let host = b.host ?? ""
                let isName = host.rangeOfCharacter(from: .letters) != nil
                if let r = check(b, timeout: isName ? 4 : 1.5) {
                    lock.lock(); results.append(r); lock.unlock()
                }
            }
        }
        q.waitUntilAllOperationsAreFinished()

        // dezelfde catalogus via naam én via IP: de naam houden, die blijft werken als het IP verandert
        func usesName(_ r: [String: Any]) -> Bool {
            let h = URL(string: r["url"] as? String ?? "")?.host ?? ""
            return h.rangeOfCharacter(from: .letters) != nil
        }
        let sorted = results.sorted { usesName($0) && !usesName($1) }
        var keys = Set<String>()
        var out: [[String: Any]] = []
        for r in sorted {
            let id = r["catalog_id"] as? String ?? ""
            let names = ((r["disk_names"] as? [String]) ?? []).sorted().joined(separator: "|")
            let key = id.isEmpty ? "d:" + names : id
            if keys.contains(key) { continue }
            keys.insert(key)
            out.append(r)
        }
        return out
    }

    // MARK: herkennen

    /// Wat de app onthoudt van een catalogus, om ze terug te vinden op een ander adres.
    static func remember(_ c: Catalog) {
        guard !c.isLocalOnly, let base = c.baseURL else { return }
        DispatchQueue.global().async {
            guard let r = check(base, timeout: 5) else { return }
            let d = UserDefaults.standard
            if let id = r["catalog_id"] as? String, !id.isEmpty { d.set(id, forKey: "cid.\(c.id)") }
            if let names = r["disk_names"] as? [String], !names.isEmpty { d.set(Array(names.prefix(200)), forKey: "disks.\(c.id)") }
            // heeft de catalogus zelf nog geen naam? Dan de naam die je hem op deze Mac gaf (zo zien collega's dezelfde naam)
            let team = r["team"] as? [String: Any]
            if team?["_meta"] != nil, ((team?["team_name"] as? String) ?? "").isEmpty, !c.name.isEmpty {
                _ = try? API.post(base, "api/team", ["settings": ["team_name": c.name], "by": Prefs.userName ?? ""])
                appLog("\(c.name): naam doorgegeven aan de catalogus")
            }
        }
    }

    /// Een catalogus kreeg op deze Mac een nieuwe naam: ook in de catalogus zelf zetten.
    static func pushName(_ c: Catalog) {
        guard !c.isLocalOnly, let base = c.baseURL, !c.name.isEmpty else { return }
        DispatchQueue.global().async {
            _ = try? API.post(base, "api/team", ["settings": ["team_name": c.name], "by": Prefs.userName ?? ""])
        }
    }

    /// Hoe zeker is het dat een gevonden catalogus deze is? 2 = zeker (zelfde vaste naam), 1 = waarschijnlijk (zelfde schijven), 0 = onbekend.
    static func score(_ c: Catalog, _ r: [String: Any]) -> Int {
        let d = UserDefaults.standard
        if let known = d.string(forKey: "cid.\(c.id)"), !known.isEmpty, known == (r["catalog_id"] as? String) { return 2 }
        let mine = Set(d.stringArray(forKey: "disks.\(c.id)") ?? [])
        let theirs = Set((r["disk_names"] as? [String]) ?? [])
        if !mine.isEmpty && Double(mine.intersection(theirs).count) >= Double(mine.count) * 0.5 { return 1 }
        return 0
    }
}


/// Home Assistant zoeken via Bonjour: geeft namen (homeassistant.local) en IP-adressen terug.
final class BonjourFinder: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var hosts: [String] = []

    /// Wacht hoogstens `timeout` seconden. Moet buiten de hoofdthread draaien.
    func find(type: String, timeout: TimeInterval) -> [String] {
        browser.delegate = self
        browser.searchForServices(ofType: type, inDomain: "local.")
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
        }
        browser.stop()
        services.forEach { $0.stop() }
        var seen = Set<String>()
        return hosts.filter { seen.insert($0).inserted }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 2.5)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        if let h = sender.hostName {
            hosts.append(h.hasSuffix(".") ? String(h.dropLast()) : h)
        }
        for a in sender.addresses ?? [] {
            let ip: String? = a.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> String? in
                guard let base = raw.baseAddress, raw.count >= MemoryLayout<sockaddr_in>.size else { return nil }
                let sa = base.assumingMemoryBound(to: sockaddr.self)
                guard sa.pointee.sa_family == UInt8(AF_INET) else { return nil }
                let sin = base.assumingMemoryBound(to: sockaddr_in.self)
                return NetFinder.ipString(UInt32(bigEndian: sin.pointee.sin_addr.s_addr))
            }
            if let ip = ip { hosts.append(ip) }
        }
    }
}
