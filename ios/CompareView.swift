import SwiftUI

struct CompareView: View {
    let initialURL: String
    @EnvironmentObject private var store: HistoryStore

    @State private var urlA = ""
    @State private var urlB = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var response: CompareResponse?
    @State private var fixCheck: SEOCheck?

    private let cats: [(String, String)] = [("onpage", "On-Page"), ("technical", "Technical"),
                                            ("offpage", "Off-Page"), ("local", "Local")]

    var body: some View {
        List {
            Section {
                TextField("Your website", text: $urlA)
                TextField("Competitor's website", text: $urlB)
                Button {
                    run()
                } label: {
                    HStack {
                        Spacer()
                        if isLoading { ProgressView().padding(.trailing, 6) }
                        Text(LocalizedStringKey(isLoading ? "Comparing…" : "Compare")).bold()
                        Spacer()
                    }
                }
                .disabled(isLoading || urlA.trimmingCharacters(in: .whitespaces).isEmpty || urlB.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("See how your site stacks up and what to fix to beat them")
                    .textCase(nil)
            } footer: {
                if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)

            if let r = response {
                Section {
                    HStack(alignment: .top) {
                        side("You", r.a)
                        side("Them", r.b)
                    }
                    Text(verdict(r.compare.overallDiff))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }

                Section("By category") {
                    ForEach(cats, id: \.0) { key, name in
                        let d = r.compare.categoryDiff[key] ?? 0
                        HStack {
                            Text(name)
                            Spacer()
                            ScoreBadge(score: score(r.a, key))
                            Text(d > 0 ? "▲ \(d)" : d < 0 ? "▼ \(-d)" : "—")
                                .font(.subheadline.bold())
                                .foregroundStyle(d > 0 ? .green : d < 0 ? .red : .secondary)
                                .frame(width: 52)
                            ScoreBadge(score: score(r.b, key))
                        }
                    }
                }

                Section("Where they beat you (\(r.compare.behind.count))") {
                    if r.compare.behind.isEmpty {
                        Text("Nothing. You match or beat them on every check.").foregroundStyle(.secondary)
                    }
                    ForEach(r.compare.behind) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(row.title).font(.subheadline.weight(.semibold))
                                Spacer()
                                if let check = r.a.checks.first(where: { $0.id == row.id }), check.needsFix {
                                    Button("Fix") { fixCheck = check }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                }
                            }
                            Text("You: \(row.youDetail)").font(.caption).foregroundStyle(.secondary)
                            Text("Them: \(row.themDetail)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Where you're ahead (\(r.compare.ahead.count))") {
                    if r.compare.ahead.isEmpty {
                        Text("No clear wins yet.").foregroundStyle(.secondary)
                    }
                    ForEach(r.compare.ahead) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.title).font(.subheadline.weight(.semibold))
                            Text("You: \(row.youDetail)").font(.caption).foregroundStyle(.secondary)
                            Text("Them: \(row.themDetail)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Compare")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if urlA.isEmpty { urlA = initialURL } }
        .sheet(item: $fixCheck) { check in
            if let r = response { FixView(scanId: r.a.scanId, siteUrl: r.a.url, check: check) }
        }
    }

    private func side(_ label: String, _ s: ScanResult) -> some View {
        VStack(spacing: 6) {
            ScoreRing(score: s.overall, size: 96, lineWidth: 10)
            Text(label).font(.caption.weight(.semibold))
            Text(HistoryStore.host(of: s.url)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func score(_ s: ScanResult, _ key: String) -> Int {
        switch key {
        case "onpage": return s.categories.onpage.score
        case "technical": return s.categories.technical.score
        case "offpage": return s.categories.offpage.score
        default: return s.categories.local.score
        }
    }

    private func verdict(_ d: Int) -> String {
        d > 0 ? "You're ahead by \(d) points." : d < 0 ? "They're ahead by \(-d) points. Here's how to catch up." : "You're tied."
    }

    private func run() {
        errorMessage = nil
        isLoading = true
        response = nil
        Task {
            do {
                let r = try await APIClient.compare(urlA: urlA, urlB: urlB)
                store.record(r.a)   // your side is saved to history; the competitor's is not
                response = r
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}
