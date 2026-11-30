import SwiftUI

/// Sheet wrapper (used from Compare). Shows the same details screen as Results.
struct FixView: View {
    let scanId: String
    let siteUrl: String
    let check: SEOCheck
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CheckDetailView(scanId: scanId, siteUrl: siteUrl, check: check, showFix: true)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

/// Details for one check: Fix button on top, then the guide, then what it is and why it matters.
struct CheckDetailView: View {
    let scanId: String
    let siteUrl: String
    let check: SEOCheck
    var showFix: Bool = true

    @EnvironmentObject private var store: HistoryStore
    @ObservedObject private var pro = StoreManager.shared
    @State private var showPaywall = false
    @State private var startAfterPurchase = false
    @State private var liveCheck: SEOCheck?
    @State private var liveScanId: String?
    @State private var fix: FixResult?
    @State private var fixDate: Date?
    @State private var loading = false
    @State private var rechecking = false
    @State private var errorMessage: String?
    @State private var recheckMessage: String?
    @State private var percent = 0
    @State private var etaSeconds = 0
    @State private var stageLabel = "Starting"

    private var shown: SEOCheck { liveCheck ?? check }
    private var currentScanId: String { liveScanId ?? scanId }
    private var host: String { HistoryStore.host(of: siteUrl) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if showFix && (shown.needsFix || (fix != nil && pro.isPro)) {
                    actionArea
                }

                if let fix, pro.isPro {
                    FixGuideView(fix: fix, check: shown)
                }

                VStack(alignment: .leading, spacing: 14) {
                    InfoBlock(title: "What it is", text: shown.what ?? "No description available.")
                    if let why = shown.why, !why.isEmpty {
                        InfoBlock(title: "Why it matters", text: why)
                    }
                    InfoBlock(title: "What we found", text: shown.detail)
                    if let pages = shown.failingPages, pages.count > 1 {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Pages affected").font(.headline)
                            ForEach(pages, id: \.self) { p in
                                let path = URL(string: p)?.path ?? p
                                Text(path.isEmpty ? "/" : path)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle(check.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            restoreSaved()
        }
        .sheet(isPresented: $showPaywall, onDismiss: {
            if startAfterPurchase && pro.isPro { Task { await load() } }
            startAfterPurchase = false
        }) {
            PaywallView()
        }
    }

    @ViewBuilder
    private var actionArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            if loading {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: Double(percent), total: 100)
                        .progressViewStyle(.linear)
                    HStack {
                        Text(L(stageLabel) + "…").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(percent)% · about \(etaSeconds)s left")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Text("We write the fix, then check it for errors before showing it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            } else {
                if let fixDate, fix != nil, pro.isPro {
                    Text("Showing your most recent fix for this item (\(fixDate.formatted(.relative(presentation: .named)))).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button {
                    if pro.isPro {
                        Task { await load() }
                    } else {
                        startAfterPurchase = true
                        showPaywall = true
                    }
                } label: {
                    HStack(spacing: 8) {
                        if !pro.isPro { Image(systemName: "lock.fill") }
                        Text(LocalizedStringKey(errorMessage != nil ? "Try again" : (fix == nil ? "Fix" : "Write a new fix")))
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    Task { await recheck() }
                } label: {
                    HStack(spacing: 8) {
                        if rechecking { ProgressView() }
                        Text(LocalizedStringKey(rechecking ? "Rechecking your site…" : "Recheck now"))
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(rechecking)

                Text("Made the change on your site? Tap Recheck to scan again and see your new score.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let recheckMessage {
                Text(recheckMessage).font(.subheadline.weight(.semibold))
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    private func restoreSaved() {
        guard fix == nil, !loading else { return }
        if let saved = FixStore.load(host: host, checkId: check.id) {
            fix = saved.fix
            fixDate = saved.date
        }
    }

    private func load() async {
        let previous = fix
        let previousDate = fixDate
        loading = true
        errorMessage = nil
        recheckMessage = nil
        fix = nil
        percent = 0
        etaSeconds = 0
        stageLabel = "Starting"
        defer { loading = false }
        do {
            let jobId = try await APIClient.startFix(scanId: currentScanId, checkId: check.id)
            var failures = 0
            while true {
                try await Task.sleep(nanoseconds: 1_000_000_000)
                do {
                    let st = try await APIClient.fixStatus(jobId: jobId)
                    failures = 0
                    withAnimation(.easeOut(duration: 0.4)) { percent = st.percent }
                    etaSeconds = st.etaSeconds
                    stageLabel = st.label
                    if st.done {
                        if let err = st.error {
                            errorMessage = err
                            fix = previous; fixDate = previousDate
                        } else if let result = st.result {
                            fix = result
                            fixDate = Date()
                            FixStore.save(result, host: host, checkId: check.id)
                        } else {
                            errorMessage = "No result came back. Please try again."
                            fix = previous; fixDate = previousDate
                        }
                        return
                    }
                } catch is CancellationError {
                    fix = previous; fixDate = previousDate
                    return
                } catch {
                    failures += 1   // tolerate a few dropped connections while polling
                    if failures >= 5 { throw error }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            fix = previous; fixDate = previousDate
        }
    }

    /// Scans the site again so you can see whether your change worked.
    private func recheck() async {
        rechecking = true
        errorMessage = nil
        recheckMessage = nil
        defer { rechecking = false }
        do {
            let before = store.history.first(where: { $0.host == host })?.overall
            let r = try await APIClient.analyze(url: siteUrl)
            store.record(r)
            liveScanId = r.scanId
            if let nc = r.checks.first(where: { $0.id == check.id }) {
                liveCheck = nc
                let change = before.map { " Overall score \($0) → \(r.overall)." } ?? " Overall score is \(r.overall)."
                recheckMessage = nc.status == "pass"
                    ? "✅ \(check.title) now passes.\(change)"
                    : "Still needs work: \(nc.detail)\(change)"
            } else {
                recheckMessage = "Recheck finished. Overall score is \(r.overall)."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct InfoBlock: View {
    let title: String
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// The full step-by-step guide returned by the server.
struct FixGuideView: View {
    let fix: FixResult
    let check: SEOCheck
    @State private var copied = false

    private var isVerified: Bool { fix.verified ?? false }
    private var whereText: String { fix.where }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            statusBox

            if !fix.summary.isEmpty {
                Text(fix.summary).font(.body)
            }

            if let page = fix.pageUrl, (check.failingPages?.count ?? 0) > 1, let path = URL(string: page)?.path {
                Text("For page: \(path.isEmpty ? "/" : path)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            if let warnings = fix.warnings, !warnings.isEmpty {
                section("Before you start", items: warnings, bullet: "exclamationmark.triangle.fill", tint: .orange)
            }

            if !fix.code.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Where to put it").font(.headline)
                    Text(whereText).font(.subheadline)

                    HStack {
                        Text("Copy & paste").font(.headline)
                        Spacer()
                        Button {
                            UIPasteboard.general.string = fix.code
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                        } label: {
                            Label(LocalizedStringKey(copied ? "Copied" : "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    ScrollView(.horizontal) {
                        Text(fix.code)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .padding()
                    }
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                }

                if let alts = fix.alternatives, !alts.isEmpty {
                    section("Other options (not code)", items: alts, bullet: "circle.fill", tint: .secondary)
                }
            }

            if !fix.steps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Step by step").font(.headline)
                    ForEach(Array(fix.steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1).").bold()
                            Text(step)
                        }
                    }
                }
            }

            if let platforms = fix.platformSteps, !platforms.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Steps for your website builder").font(.headline)
                    ForEach(platforms, id: \.self) { p in
                        DisclosureGroup(p.platform) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(p.steps.enumerated()), id: \.offset) { i, s in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("\(i + 1).").bold()
                                        Text(s)
                                    }
                                    .font(.subheadline)
                                }
                            }
                            .padding(.top, 6)
                        }
                    }
                }
            }

            if let verify = fix.verify, !verify.isEmpty {
                section("How to check it worked", items: verify, bullet: "checkmark.circle", tint: .green)
            }
        }
    }

    @ViewBuilder
    private var statusBox: some View {
        if isVerified {
            VStack(alignment: .leading, spacing: 6) {
                Label("Checked before showing you", systemImage: "checkmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                ForEach(fix.verification ?? [], id: \.self) { v in
                    Text("• \(v)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Label("Code withheld for your safety", systemImage: "exclamationmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                ForEach(fix.problems ?? [], id: \.self) { p in
                    Text("• \(p)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func section(_ title: String, items: [String], bullet: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: bullet).foregroundStyle(tint).font(.caption).padding(.top, 3)
                    Text(item).font(.subheadline)
                }
            }
        }
    }
}
