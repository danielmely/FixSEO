import SwiftUI

struct ResultsView: View {
    let result: ScanResult
    var showFixes: Bool = true
    @EnvironmentObject private var store: HistoryStore

    /// A fresh scan replaces the one we were opened with.
    @State private var fresh: ScanResult?
    /// The site type that was set when these results were produced.
    @State private var scannedPlatform: String?
    @State private var rescanning = false
    @State private var rescanError: String?

    private var current: ScanResult { fresh ?? result }
    private var host: String { HistoryStore.host(of: current.url) }
    private var platformId: String { store.platform(for: host) }
    /// Changing the site type makes these results out of date until the site is scanned again.
    private var isStale: Bool { showFixes && (scannedPlatform ?? platformId) != platformId }

    private var platformBinding: Binding<String> {
        Binding(get: { platformId }, set: { store.platforms[host] = $0 })
    }

    var body: some View {
        List {
            if showFixes {
                Section {
                    Picker("Site type", selection: platformBinding) {
                        Text("Select your site type").tag("")
                        ForEach(SitePlatform.all) { p in Text(p.name).tag(p.id) }
                    }
                    if isStale {
                        Text("You changed your site type. Rescan to update your results and fixes.")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        Button {
                            Task { await rescan() }
                        } label: {
                            HStack {
                                if rescanning { ProgressView() }
                                Text("Rescan now")
                            }
                        }
                        .disabled(rescanning)
                    }
                    if let rescanError { Text(rescanError).font(.footnote).foregroundStyle(.red) }
                }
            }

            Section {
                VStack(spacing: 16) {
                    ScoreRing(score: current.overall, size: 120, lineWidth: 12)
                    Text(current.url)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    HStack(spacing: 12) {
                        ForEach(SEOCategory.allCases) { cat in
                            VStack(spacing: 6) {
                                ScoreRing(score: cat.score(in: current.categories), size: 62, lineWidth: 7)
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

            if let pages = current.pages, pages.count > 1 {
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
                let checks = current.checks.filter { $0.category == cat.rawValue }
                Section {
                    ForEach(checks) { check in
                        NavigationLink {
                            CheckDetailView(scanId: current.scanId, siteUrl: current.url, check: check, showFix: showFixes, fixLocked: isStale)
                        } label: {
                            CheckRow(check: check, showFix: showFixes)
                        }
                    }
                } header: {
                    Label(cat.title, systemImage: cat.icon)
                }
            }
        }
        .onAppear { if scannedPlatform == nil { scannedPlatform = platformId } }
        .navigationTitle("Results")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink(value: Route.compare(current.url)) {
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

extension ResultsView {
    @MainActor
    fileprivate func rescan() async {
        rescanning = true
        rescanError = nil
        defer { rescanning = false }
        do {
            let r = try await APIClient.analyze(url: current.url)
            store.record(r)
            fresh = r
            scannedPlatform = platformId
        } catch {
            rescanError = error.localizedDescription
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
