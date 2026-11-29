import Foundation

struct CategoryScore: Codable {
    let score: Int
}

struct Categories: Codable {
    let onpage: CategoryScore
    let technical: CategoryScore
    let offpage: CategoryScore
    let local: CategoryScore
}

struct SEOCheck: Codable, Identifiable {
    let id: String
    let category: String
    let title: String
    let status: String   // pass | warn | fail | info
    let points: Int
    let max: Int
    let detail: String

    var needsFix: Bool { status == "fail" || status == "warn" }
}

struct ScanResult: Codable {
    let scanId: String
    let url: String
    let overall: Int
    let categories: Categories
    let checks: [SEOCheck]
}

struct FixResult: Codable {
    let checkId: String
    let title: String
    let summary: String
    let steps: [String]
    let code: String
    let `where`: String
}

enum SEOCategory: String, CaseIterable, Identifiable {
    case onpage, technical, offpage, local
    var id: String { rawValue }

    var title: String {
        switch self {
        case .onpage: return "On-Page"
        case .technical: return "Technical"
        case .offpage: return "Off-Page"
        case .local: return "Local"
        }
    }

    var icon: String {
        switch self {
        case .onpage: return "doc.text"
        case .technical: return "gearshape.2"
        case .offpage: return "link"
        case .local: return "mappin.and.ellipse"
        }
    }

    func score(in c: Categories) -> Int {
        switch self {
        case .onpage: return c.onpage.score
        case .technical: return c.technical.score
        case .offpage: return c.offpage.score
        case .local: return c.local.score
        }
    }
}

struct TopSite: Codable, Identifiable {
    let rank: Int
    let domain: String
    let url: String
    let score: Int
    let overall: Int
    let categories: Categories
    var id: String { domain }
}

struct TopResponse: Codable {
    let ready: Bool
    let scanned: Int
    let total: Int
    let source: String
    let updatedAt: String?
    let sites: [TopSite]
}

enum Route: Hashable {
    case results(ScanResult, fixes: Bool)
    case site(String)
    case top
    case account
}

extension ScanResult: Hashable {
    static func == (l: ScanResult, r: ScanResult) -> Bool { l.scanId == r.scanId }
    func hash(into h: inout Hasher) { h.combine(scanId) }
}
