// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import Foundation

/// Eén catalogus (een Home Assistant met de add-on), bv. Thuis of Werk.
struct Catalog: Codable, Equatable {
    var id: String
    var name: String
    var url: String          // bv. http://homeassistant.local:8099
    var keepLocal: Bool      // kopie op deze Mac bewaren (ook offline te gebruiken)
    var localPort: Int       // vaste poort voor de kopie, zodat de pagina haar instellingen onthoudt
    var localOnly: Bool? = nil   // catalogus die alleen op deze Mac bestaat (geen Home Assistant, geen server)

    var isLocalOnly: Bool { localOnly == true }

    var baseURL: URL? {
        if isLocalOnly { return URL(string: "http://127.0.0.1:\(localPort + 2000)") }
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.lowercased().hasPrefix("http") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        return URL(string: s)
    }
}

/// Bewaart de lijst catalogi en de sync-gegevens in de instellingen van de app.
final class CatalogStore {
    static let shared = CatalogStore()
    private let defaults = UserDefaults.standard

    var catalogs: [Catalog] {
        didSet { save() }
    }
    var selectedID: String {
        didSet { defaults.set(selectedID, forKey: "selected") }
    }

    private init() {
        if let data = defaults.data(forKey: "catalogs"),
           let list = try? JSONDecoder().decode([Catalog].self, from: data), !list.isEmpty {
            catalogs = list
        } else {
            // eerste start: een catalogus alleen op deze Mac, zodat alles meteen werkt zonder server
            catalogs = [
                Catalog(id: "eigen", name: "Mijn schijven", url: "", keepLocal: false, localPort: 18101, localOnly: true),
            ]
        }
        selectedID = defaults.string(forKey: "selected") ?? "eigen"
        if !catalogs.contains(where: { $0.id == selectedID }) { selectedID = catalogs.first?.id ?? "" }
        save()
    }

    var selected: Catalog? { catalogs.first { $0.id == selectedID } }

    func save() {
        if let data = try? JSONEncoder().encode(catalogs) { defaults.set(data, forKey: "catalogs") }
    }

    func update(_ c: Catalog) {
        if let i = catalogs.firstIndex(where: { $0.id == c.id }) { catalogs[i] = c } else { catalogs.append(c) }
    }

    func remove(id: String) {
        catalogs.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: folder(for: id))
        if selectedID == id { selectedID = catalogs.first?.id ?? "" }
    }

    func newPort() -> Int {
        (catalogs.map { $0.localPort }.max() ?? 18100) + 1
    }

    // MARK: kopie op de Mac

    /// ~/Library/Application Support/Schijfcatalogus/<id>/
    func folder(for id: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Schijfcatalogus", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    func localDB(for id: String) -> URL { folder(for: id).appendingPathComponent("catalog.db") }

    func hasLocalCopy(_ id: String) -> Bool { FileManager.default.fileExists(atPath: localDB(for: id).path) }

    func lastSync(_ id: String) -> Date? { defaults.object(forKey: "lastSync.\(id)") as? Date }
    func setLastSync(_ id: String, _ d: Date) { defaults.set(d, forKey: "lastSync.\(id)") }
    func etag(_ id: String) -> String? { defaults.string(forKey: "etag.\(id)") }
    func setEtag(_ id: String, _ t: String?) { defaults.set(t, forKey: "etag.\(id)") }
}

/// Datum in Belgische notatie: 12/11 19:50
func shortDate(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "nl_BE")
    f.dateFormat = Calendar.current.isDateInToday(d) ? "'vandaag' HH:mm" : "dd/MM HH:mm"
    return f.string(from: d)
}
