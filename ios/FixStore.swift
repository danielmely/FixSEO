import Foundation

/// Remembers the most recent fix for each check, per website, so it is still there after you leave the screen or close the app.
struct SavedFix: Codable {
    let date: Date
    let fix: FixResult
}

enum FixStore {
    private static let key = "fx_savedFixes"
    private static let maxItems = 60

    private static func all() -> [String: SavedFix] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let dict = try? JSONDecoder().decode([String: SavedFix].self, from: data) else { return [:] }
        return dict
    }

    private static func write(_ dict: [String: SavedFix]) {
        if let data = try? JSONEncoder().encode(dict) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func id(host: String, checkId: String) -> String { "\(host)|\(checkId)" }

    static func load(host: String, checkId: String) -> SavedFix? {
        all()[id(host: host, checkId: checkId)]
    }

    static func save(_ fix: FixResult, host: String, checkId: String) {
        var dict = all()
        dict[id(host: host, checkId: checkId)] = SavedFix(date: Date(), fix: fix)
        if dict.count > maxItems {
            let oldest = dict.sorted { $0.value.date < $1.value.date }.prefix(dict.count - maxItems)
            for (k, _) in oldest { dict.removeValue(forKey: k) }
        }
        write(dict)
    }

    static func exportAll() -> [String: SavedFix] { all() }

    /// Adds fixes from another device, keeping whichever copy is newer.
    static func merge(_ other: [String: SavedFix]) {
        var dict = all()
        for (k, v) in other where (dict[k]?.date ?? .distantPast) < v.date { dict[k] = v }
        write(dict)
    }

    static func clearAll() { UserDefaults.standard.removeObject(forKey: key) }
}
