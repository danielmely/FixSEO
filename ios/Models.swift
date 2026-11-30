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
    let failingPages: [String]?
    let what: String?
    let why: String?

    var needsFix: Bool { status == "fail" || status == "warn" }
}

struct ScanResult: Codable {
    let scanId: String
    let url: String
    let overall: Int
    let categories: Categories
    let checks: [SEOCheck]
    let pagesScanned: Int?
    let pages: [PageScore]?
}

struct PageScore: Codable, Identifiable {
    let url: String
    let path: String
    let overall: Int
    let categories: Categories
    var id: String { url }
}

struct CompareRow: Codable, Identifiable {
    let id: String
    let category: String
    let title: String
    let you: String
    let them: String
    let youDetail: String
    let themDetail: String
}

struct CompareSummary: Codable {
    let overallDiff: Int
    let categoryDiff: [String: Int]
    let behind: [CompareRow]
    let ahead: [CompareRow]
}

struct CompareResponse: Codable {
    let a: ScanResult
    let b: ScanResult
    let compare: CompareSummary
}

struct AlertItem: Codable, Identifiable, Hashable {
    var id = UUID()
    let host: String
    let old: Int
    let new: Int
    let date: Date
    var read: Bool = false
}

struct FixResult: Codable {
    let checkId: String
    let title: String
    let summary: String
    let steps: [String]
    let code: String
    let `where`: String
    let pageUrl: String?
    let verified: Bool?
    let verification: [String]?
    let problems: [String]?
    let language: String?
    let alternatives: [String]?
    let platformSteps: [PlatformSteps]?
    let platform: String?
    let verify: [String]?
    let warnings: [String]?
    let placeholders: [String]?
}

struct FixJob: Codable { let jobId: String }

struct FixStatus: Codable {
    let percent: Int
    let etaSeconds: Int
    let label: String
    let done: Bool
    let error: String?
    let result: FixResult?
}

struct PlatformSteps: Codable, Hashable {
    let platform: String
    let steps: [String]
}

enum SEOCategory: String, CaseIterable, Identifiable {
    case onpage, technical, offpage, local
    var id: String { rawValue }

    var title: String {
        switch self {
        case .onpage: return L("On-Page")
        case .technical: return L("Technical")
        case .offpage: return L("Off-Page")
        case .local: return L("Local")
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
    case compare(String)
    case alerts
}

extension ScanResult: Hashable {
    static func == (l: ScanResult, r: ScanResult) -> Bool { l.scanId == r.scanId }
    func hash(into h: inout Hasher) { h.combine(scanId) }
}
