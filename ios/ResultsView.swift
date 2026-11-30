import SwiftUI

struct ResultsView: View {
    let result: ScanResult
    var showFixes: Bool = true
    @EnvironmentObject private var store: HistoryStore

    private var host: String { HistoryStore.host(of: result.url) }

    var body: some View {
        List {
            Section {
                VStack(spacing: 16) {
                    ScoreRing(score: result.overall, size: 120, lineWidth: 12)
                    Text(result.url)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    HStack(spacing: 12) {
                        ForEach(SEOCategory.allCases) { cat in
                            VStack(spacing: 6) {
                                ScoreRing(score: cat.score(in: result.categories), size: 62, lineWidth: 7)
                                Text(cat.title)
                                    .font(.caption2.weight(.medium))
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            if let pages = result.pages, pages.count > 1 {
                Section("Pages scanned (\(pages.count))") {
                    ForEach(pages) { p in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.path).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("On \(p.categories.onpage.score) · Tech \(p.categories.technical.score) · Off \(p.categories.offpage.score) · Local \(p.categories.local.score)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            ScoreBadge(score: p.overall)
                        }
                    }
                }
            }

            ForEach(SEOCategory.allCases) { cat in
                let checks = result.checks.filter { $0.category == cat.rawValue }
                Section {
                    ForEach(checks) { check in
                        NavigationLink {
                            CheckDetailView(scanId: result.scanId, siteUrl: result.url, check: check, showFix: showFixes)
                        } label: {
                            CheckRow(check: check, showFix: showFixes)
                        }
                    }
                } header: {
                    Label(cat.title, systemImage: cat.icon)
                }
            }
        }
        .navigationTitle("Results")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink(value: Route.compare(result.url)) {
                    Label("Compare", systemImage: "arrow.left.arrow.right")
                }
                Button {
                    store.toggleSite(host)
                } label: {
                    Label(store.isSaved(host) ? "Saved" : "Save to Your Websites",
                          systemImage: store.isSaved(host) ? "star.fill" : "star")
                        .foregroundStyle(.yellow)
                }
            }
        }
    }
}

struct CheckRow: View {
    let check: SEOCheck
    var showFix: Bool = true

    private var icon: (String, Color) {
        switch check.status {
        case "pass": return ("checkmark.circle.fill", .green)
        case "warn": return ("exclamationmark.triangle.fill", .orange)
        case "fail": return ("xmark.circle.fill", .red)
        default: return ("info.circle.fill", .gray)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon.0).foregroundStyle(icon.1).font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(check.title).font(.subheadline.weight(.semibold))
                Text(check.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if check.needsFix && showFix {
                Text("Fix")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.accentColor, in: Capsule())
            }
        }
        .padding(.vertical, 2)
    }
}
