import SwiftUI

struct WebsiteDetailView: View {
    let host: String
    let onRescan: (String) -> Void

    @EnvironmentObject private var store: HistoryStore
    @Environment(\.dismiss) private var dismiss

    private var records: [ScanRecord] { store.records(for: host) }

    var body: some View {
        List {
            if let cur = records.first {
                Section {
                    VStack(spacing: 14) {
                        ScoreRing(score: cur.overall, size: 120, lineWidth: 12)
                        Text("Current score").font(.caption).foregroundStyle(.secondary)
                        HStack {
                            mini("On-Page", cur.onpage)
                            mini("Technical", cur.technical)
                            mini("Off-Page", cur.offpage)
                            mini("Local", cur.local)
                        }
                        if let first = records.last, records.count > 1 {
                            let d = cur.overall - first.overall
                            Text("\(d >= 0 ? "▲" : "▼") \(abs(d)) points since first scan")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(d >= 0 ? .green : .red)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
            }

            Section {
                Button {
                    onRescan(records.first?.url ?? host)
                } label: {
                    Label("Rescan now", systemImage: "arrow.clockwise")
                }
                NavigationLink(value: Route.compare(records.first?.url ?? host)) {
                    Label("Compare with a competitor", systemImage: "arrow.left.arrow.right")
                }
                Button(role: .destructive) {
                    store.toggleSite(host)
                    dismiss()
                } label: {
                    Label("Remove from Your Websites", systemImage: "trash")
                }
            }

            Section("Score history") {
                if records.isEmpty {
                    Text("No scans yet.").foregroundStyle(.secondary)
                }
                ForEach(records) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline.weight(.semibold))
                            Text("On \(r.onpage) · Tech \(r.technical) · Off \(r.offpage) · Local \(r.local)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        ScoreBadge(score: r.overall)
                    }
                }
            }
        }
        .navigationTitle(host)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func mini(_ label: String, _ score: Int) -> some View {
        VStack(spacing: 4) {
            ScoreRing(score: score, size: 54, lineWidth: 6)
            Text(label).font(.caption2)
        }
        .frame(maxWidth: .infinity)
    }
}
