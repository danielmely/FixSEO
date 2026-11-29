import SwiftUI

struct ResultsView: View {
    let result: ScanResult
    var showFixes: Bool = true
    @EnvironmentObject private var store: HistoryStore
    @State private var selectedCheck: SEOCheck?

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

            ForEach(SEOCategory.allCases) { cat in
                let checks = result.checks.filter { $0.category == cat.rawValue }
                Section {
                    ForEach(checks) { check in
                        CheckRow(check: check, showFix: showFixes) {
                            if check.needsFix && showFixes { selectedCheck = check }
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
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.toggleSite(host)
                } label: {
                    Label(store.isSaved(host) ? "Saved" : "Save to Your Websites",
                          systemImage: store.isSaved(host) ? "star.fill" : "star")
                        .foregroundStyle(.yellow)
                }
            }
        }
        .sheet(item: $selectedCheck) { check in
            FixView(scanId: result.scanId, check: check)
        }
    }
}

struct CheckRow: View {
    let check: SEOCheck
    var showFix: Bool = true
    let onFix: () -> Void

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
                Button("Fix", action: onFix)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }
}
