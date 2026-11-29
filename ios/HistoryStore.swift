import Foundation
import SwiftUI

struct ScanRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    let host: String
    let url: String
    let date: Date
    let overall: Int
    let onpage: Int
    let technical: Int
    let offpage: Int
    let local: Int
}

/// Stores scan history and tracked websites on this device (UserDefaults).
final class HistoryStore: ObservableObject {
    @Published var history: [ScanRecord] { didSet { save() } }
    @Published var sites: [String] { didSet { save() } }
    /// Websites hidden from Recent Searches (their score history is kept if they're saved in Your Websites).
    @Published var hiddenFromRecent: [String] { didSet { save() } }

    private let defaults = UserDefaults.standard

    init() {
        if let d = defaults.data(forKey: "fx_history"),
           let h = try? JSONDecoder().decode([ScanRecord].self, from: d) {
            history = h
        } else { history = [] }
        sites = defaults.stringArray(forKey: "fx_sites") ?? []
        hiddenFromRecent = defaults.stringArray(forKey: "fx_hidden") ?? []
    }

    private func save() {
        if let d = try? JSONEncoder().encode(history) { defaults.set(d, forKey: "fx_history") }
        defaults.set(sites, forKey: "fx_sites")
        defaults.set(hiddenFromRecent, forKey: "fx_hidden")
    }

    static func host(of url: String) -> String {
        var h = URL(string: url)?.host ?? url
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }

    // MARK: - Recording

    func record(_ r: ScanResult) {
        let host = Self.host(of: r.url)
        let saveHistory = defaults.object(forKey: "saveHistory") as? Bool ?? true
        if defaults.bool(forKey: "autoSave") && !sites.contains(host) { sites.append(host) }
        guard saveHistory || sites.contains(host) else { return }
        let rec = ScanRecord(host: host, url: r.url, date: Date(), overall: r.overall,
                             onpage: r.categories.onpage.score, technical: r.categories.technical.score,
                             offpage: r.categories.offpage.score, local: r.categories.local.score)
        hiddenFromRecent.removeAll { $0 == host }
        history.insert(rec, at: 0)
        if history.count > 200 { history.removeLast(history.count - 200) }
    }

    // MARK: - Queries

    /// Most recent scan per website, newest first.
    func recent(limit: Int = 20) -> [ScanRecord] {
        var seen = Set<String>()
        var out: [ScanRecord] = []
        for r in history where !seen.contains(r.host) && !hiddenFromRecent.contains(r.host) {
            seen.insert(r.host); out.append(r)
            if out.count >= limit { break }
        }
        return out
    }

    func records(for host: String) -> [ScanRecord] { history.filter { $0.host == host } }
    func isSaved(_ host: String) -> Bool { sites.contains(host) }

    func toggleSite(_ host: String) {
        if let i = sites.firstIndex(of: host) { sites.remove(at: i) } else { sites.append(host) }
    }

    // MARK: - Clearing

    /// Remove one website from Recent Searches (swipe to delete).
    /// Saved websites keep their score history but disappear from the recent list.
    func deleteRecent(_ host: String) {
        if sites.contains(host) {
            if !hiddenFromRecent.contains(host) { hiddenFromRecent.append(host) }
        } else {
            history.removeAll { $0.host == host }
        }
    }

    func clearRecent() {
        history = history.filter { sites.contains($0.host) }
        hiddenFromRecent = sites
    }
    func clearSites() {
        history = history.filter { !sites.contains($0.host) }
        hiddenFromRecent.removeAll { sites.contains($0) }
        sites = []
    }

    func resetAll() {
        history = []; sites = []; hiddenFromRecent = []
        for k in ["saveHistory", "autoSave", "displayName", "isNightMode"] { defaults.removeObject(forKey: k) }
    }

    // MARK: - Export

    func exportFileURL() -> URL? {
        struct Export: Codable {
            let displayName: String
            let saveHistory: Bool
            let autoSave: Bool
            let sites: [String]
            let history: [ScanRecord]
        }
        let e = Export(displayName: defaults.string(forKey: "displayName") ?? "",
                       saveHistory: defaults.object(forKey: "saveHistory") as? Bool ?? true,
                       autoSave: defaults.bool(forKey: "autoSave"),
                       sites: sites, history: history)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(e) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fixseo-data.json")
        try? data.write(to: url)
        return url
    }
}

// MARK: - Shared small views

struct ScoreBadge: View {
    let score: Int
    var body: some View {
        Text("\(score)")
            .font(.subheadline.bold())
            .foregroundStyle(.white)
            .frame(minWidth: 40)
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(scoreColor(score), in: RoundedRectangle(cornerRadius: 10))
    }
}

func relativeDate(_ d: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .short
    return f.localizedString(for: d, relativeTo: Date())
}
