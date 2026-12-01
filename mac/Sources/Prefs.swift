// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import Foundation

/// Wat de app per schijf onthoudt: in welke catalogus ze staat en of ze automatisch geïndexeerd mag worden.
struct DiskPref: Codable {
    var catalogID: String
    var mode: String          // "auto", "ask" of "never"
    var thumbs: Bool? = nil   // na het indexeren ook miniaturen maken
}

/// Een eigen bestemming, bv. Vakantiefoto's -> ~/Documents/Vakantie fotos
struct Dest: Codable {
    var id: String
    var name: String
    var path: String
    var catalogID: String
}

/// Kleine instellingen van de app (bewaard in de gebruikersinstellingen van macOS).
enum Prefs {
    private static let d = UserDefaults.standard

    /// Schijven automatisch indexeren bij het insteken (één vinkje voor alles).
    static var autoIndex: Bool {
        get { d.object(forKey: "autoIndex") as? Bool ?? true }
        set { d.set(newValue, forKey: "autoIndex") }
    }

    /// Geheugenkaarten van camera's automatisch controleren bij het insteken.
    static var autoCard: Bool {
        get { d.object(forKey: "autoCard") as? Bool ?? true }
        set { d.set(newValue, forKey: "autoCard") }
    }

    /// De Mac zelf één keer per dag bijwerken.
    static var macDaily: Bool {
        get { d.object(forKey: "macDaily") as? Bool ?? true }
        set { d.set(newValue, forKey: "macDaily") }
    }

    /// "Wie ben je?": de naam waarmee deze Mac indexeert.
    static var userName: String? {
        get { d.string(forKey: "userName") }
        set { d.set(newValue, forKey: "userName") }
    }

    static var lastMacIndex: Date? {
        get { d.object(forKey: "lastMacIndex") as? Date }
        set { d.set(newValue, forKey: "lastMacIndex") }
    }

    /// Naam van deze Mac in de catalogus, en in welke catalogus hij staat.
    static var macName: String? {
        get { d.string(forKey: "macName") }
        set { d.set(newValue, forKey: "macName") }
    }
    static var macCatalogID: String? {
        get { d.string(forKey: "macCatalogID") }
        set { d.set(newValue, forKey: "macCatalogID") }
    }

    /// Eigen bestemmingen (bv. Vakantiefoto's) tonen.
    static var showDest: Bool {
        get { d.object(forKey: "showDest") as? Bool ?? true }
        set { d.set(newValue, forKey: "showDest") }
    }

    static var dests: [Dest] {
        get { (d.data(forKey: "dests")).flatMap { try? JSONDecoder().decode([Dest].self, from: $0) } ?? [] }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "dests") }
    }

    /// Mappen per soort project. Aan te passen via het menu: Mapstructuren…
    static let defaultTemplates: [String: (folders: [String], media: String)] = [
        "video": (["00_RENDER", "01_PROJECT", "02_MEDIA", "03_MUSIC", "04_ASSETS"], "02_MEDIA"),
        "foto": (["00_FOTO_EXPORTS", "01_LR_CATALOG", "02_RAW_FOTOS"], "02_RAW_FOTOS"),
        "los": ([], ""),
    ]
    static var templates: [String: (folders: [String], media: String)] {
        var out = defaultTemplates
        for k in ["video", "foto"] {
            if let f = d.stringArray(forKey: "tpl.\(k).folders") { out[k] = (f, d.string(forKey: "tpl.\(k).media") ?? "") }
        }
        return out
    }
    static func setTemplate(_ k: String, folders: [String]?, media: String) {
        if let f = folders {
            d.set(f, forKey: "tpl.\(k).folders")
            d.set(media, forKey: "tpl.\(k).media")
        } else {
            d.removeObject(forKey: "tpl.\(k).folders")
            d.removeObject(forKey: "tpl.\(k).media")
        }
    }

    static func disk(_ name: String) -> DiskPref? {
        guard let data = d.data(forKey: "disk." + name) else { return nil }
        return try? JSONDecoder().decode(DiskPref.self, from: data)
    }

    /// Waren bij de laatste keer alle miniaturen van deze schijf af?
    static func thumbsDone(_ name: String) -> Bool { d.bool(forKey: "thumbsDone." + name) }
    static func setThumbsDone(_ name: String, _ v: Bool) { d.set(v, forKey: "thumbsDone." + name) }

    static func setDisk(_ name: String, _ p: DiskPref?) {
        if let p = p, let data = try? JSONEncoder().encode(p) {
            d.set(data, forKey: "disk." + name)
        } else {
            d.removeObject(forKey: "disk." + name)
        }
    }
}
