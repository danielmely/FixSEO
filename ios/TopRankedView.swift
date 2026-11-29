import SwiftUI

struct TopRankedView: View {
    let onScan: (String) -> Void
    @State private var response: TopResponse?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                if let r = response {
                    Text(r.ready
                         ? "Ranked by FixSEO score (On-Page, Technical, Off-Page) across the web's most-visited sites. Updated daily."
                         : "Scanning the web's biggest sites… \(r.scanned) of \(r.total) done. The ranking fills in as results come in.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                } else {
                    HStack { ProgressView(); Text("Loading…").foregroundStyle(.secondary) }
                }
            }

            if let r = response {
                if r.sites.isEmpty {
                    Text("Building the first ranking. This takes a few minutes after the server starts. Check back soon.")
                        .foregroundStyle(.secondary)
                }
                ForEach(r.sites) { s in
                    Button { onScan(s.url) } label: {
                        HStack(spacing: 12) {
                            Text("#\(s.rank)")
                                .font(.subheadline.bold())
                                .foregroundStyle(.secondary)
                                .frame(width: 40, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.domain).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Text("On \(s.categories.onpage.score) · Tech \(s.categories.technical.score) · Off \(s.categories.offpage.score)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            ScoreBadge(score: s.score)
                        }
                    }
                }
            }
        }
        .navigationTitle("Top Ranked")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Refresh every few seconds until the daily scan has finished
            while !Task.isCancelled {
                do {
                    response = try await APIClient.top()
                    errorMessage = nil
                    if response?.ready == true { break }
                } catch {
                    if response == nil { errorMessage = "Couldn't load the ranking. Try again shortly." }
                }
                try? await Task.sleep(nanoseconds: 6_000_000_000)
            }
        }
    }
}
