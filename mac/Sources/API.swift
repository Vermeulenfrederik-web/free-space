// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import Foundation

/// De catalogus antwoordde, maar zei nee.
struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// De catalogus was niet te bereiken (later opnieuw proberen).
struct NetError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Eenvoudige, wachtende verzoeken naar de catalogus (alleen gebruiken buiten de hoofdthread).
enum API {
    static func request(_ url: URL, method: String = "GET", json: Any? = nil, timeout: TimeInterval = 30) throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalCacheData
        if let json = json {
            req.httpBody = try JSONSerialization.data(withJSONObject: json, options: [])
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let sem = DispatchSemaphore(value: 0)
        var out: [String: Any]? = nil
        var failure: Error? = nil
        URLSession.shared.dataTask(with: req) { data, resp, err in
            defer { sem.signal() }
            if let err = err { failure = err; return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let obj = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
            if let dict = obj as? [String: Any] {
                if let e = dict["error"] as? String { failure = APIError(message: e); return }
                if code >= 400 { failure = APIError(message: "Fout \(code) van de catalogus"); return }
                out = dict
            } else if obj is [Any] {
                out = ["list": obj as Any]
            } else {
                failure = APIError(message: "Onverwacht antwoord van de catalogus (\(code))")
            }
        }.resume()
        sem.wait()
        if let f = failure { throw f }
        return out ?? [:]
    }

    static func get(_ base: URL, _ path: String, timeout: TimeInterval = 10) throws -> [String: Any] {
        guard let url = URL(string: path, relativeTo: base) else { throw APIError(message: "Ongeldig adres") }
        return try request(url.absoluteURL, timeout: timeout)
    }

    static func post(_ base: URL, _ path: String, _ body: Any, timeout: TimeInterval = 120) throws -> [String: Any] {
        guard let url = URL(string: path, relativeTo: base) else { throw APIError(message: "Ongeldig adres") }
        var lastError: Error = APIError(message: "?")
        for attempt in 1...3 {
            do { return try request(url.absoluteURL, method: "POST", json: body, timeout: timeout) }
            catch let e as APIError { throw e }          // de catalogus zegt nee: niet opnieuw proberen
            catch { lastError = error; Thread.sleep(forTimeInterval: 1.5 * Double(attempt)) }
        }
        throw NetError(message: "Versturen naar de catalogus mislukt: \(lastError.localizedDescription)")
    }

    /// Antwoordt de catalogus? Een drukke Home Assistant (Pi) mag wat trager zijn: één keer opnieuw proberen.
    static func reachable(_ base: URL) -> Bool {
        if (try? get(base, "api/status", timeout: 5)) != nil { return true }
        return (try? get(base, "api/status", timeout: 8)) != nil
    }

    /// Stuurt een ingelezen schijf naar de catalogus, in stukken (zoals de webpagina).
    /// chunk(i) geeft de rijen van stuk i.
    static func upload(_ base: URL, info: [String: Any], user: String, decision: String, chunks: Int,
                       chunk: (Int) throws -> [[Any]], progress: (Double) -> Void, cancelled: () -> Bool,
                       localUpdate: Bool = false) throws -> [String: Any] {
        let start = try post(base, "api/upload_start", ["info": info, "user": user, "decision": decision,
                                                         "sync": NSNull(), "append": false, "local_update": localUpdate])
        guard let token = start["token"] as? String else { throw APIError(message: "Geen antwoord van de catalogus") }
        for i in 0..<chunks {
            if cancelled() { throw CancelledError() }
            _ = try post(base, "api/upload_chunk", ["token": token, "entries": try chunk(i)])
            progress(Double(i + 1) / Double(max(chunks, 1)))
        }
        return try post(base, "api/upload_finish", ["token": token], timeout: 900)
    }
}

/// Melding naar de telefoon via Home Assistant (de Free Space add-on geeft ze door aan de notify-dienst).
enum HANotify {
    /// Kan er een melding gestuurd worden? Alleen bij een catalogus op Home Assistant (niet bij "alleen op deze Mac").
    static var possible: Bool {
        guard Prefs.haNotify != "off", let c = CatalogStore.shared.selected else { return false }
        return !c.isLocalOnly && c.baseURL != nil
    }

    static func send(_ title: String, _ message: String) {
        let svc = Prefs.haNotify
        guard svc != "off", let c = CatalogStore.shared.selected, !c.isLocalOnly, let base = c.baseURL else { return }
        let user = Prefs.userName ?? ""
        DispatchQueue.global(qos: .utility).async {
            do {
                _ = try API.post(base, "api/notify", ["service": svc, "user": user, "title": title, "message": message], timeout: 10)
            } catch {
                appLog("Melding via Home Assistant mislukt: \(error)")
            }
        }
    }
}
