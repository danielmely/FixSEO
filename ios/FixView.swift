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
    /// True after the site type was changed and before the site is scanned again.
    var fixLocked: Bool = false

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
    private var platformId: String { store.platform(for: host) }
    /// Fixes are saved per website AND site type, because the steps differ by platform.
    private var saveKey: String { "\(host)|\(platformId)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if showFix && (shown.needsFix || (fix != nil && pro.isPro)) {
                    actionArea
                }

                if let fix, pro.isPro {
                    FixGuideView(fix: fix, check: shown)
                }

                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("What we found").font(.title3.weight(.bold))
                        Text(shown.detail).font(.body).foregroundStyle(.secondary)
                        if let pages = shown.failingPages, pages.count > 1 {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Pages affected").font(.subheadline.weight(.semibold)).padding(.top, 6)
                                ForEach(pages, id: \.self) { p in
                                    let path = URL(string: p)?.path ?? p
                                    Text(path.isEmpty ? "/" : path)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    FoldBlock(title: "What it is", text: shown.what ?? "No description available.")
                    if let why = shown.why, !why.isEmpty {
                        FoldBlock(title: "Why it matters", text: why)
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
            } else if fixLocked {
                Text("You changed your site type. Go back and tap Rescan now to update your results, then tap Fix.")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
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
        if let saved = FixStore.load(host: saveKey, checkId: check.id) {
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
            let jobId = try await APIClient.startFix(scanId: currentScanId, checkId: check.id, platform: platformId)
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
                            FixStore.save(result, host: saveKey, checkId: check.id)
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

/// A big, bold title row with a chevron that expands to its content.
private struct FoldCard<Content: View>: View {
    let title: Text
    var startOpen: Bool = false
    @ViewBuilder var content: () -> Content
    @State private var open: Bool

    init(title: Text, startOpen: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.startOpen = startOpen
        self.content = content
        _open = State(initialValue: startOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { open.toggle() }
            } label: {
                HStack {
                    title
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                VStack(alignment: .leading, spacing: 10) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .transition(.opacity)
            }
        }
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Convenience for a card that only holds one short paragraph.
private struct FoldBlock: View {
    let title: LocalizedStringKey
    let text: String
    var body: some View {
        FoldCard(title: Text(title)) {
            Text(text).font(.body).foregroundStyle(.secondary)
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

/// The fix. Every section is a collapsible card; the steps start open because they are the point.
struct FixGuideView: View {
    let fix: FixResult
    let check: SEOCheck
    @State private var copied = false

    private var isVerified: Bool { fix.verified ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let ph = fix.placeholders, !ph.isEmpty {
                Label("Replace the \(ph.count) [REPLACE: …] item(s) in the code with your real details before you publish.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if !isVerified {
                Label("Code withheld for your safety", systemImage: "exclamationmark.shield.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            if !fix.code.isEmpty {
                FoldCard(title: Text("Where to put it")) {
                    Text(fix.where).font(.body).foregroundStyle(.secondary)
                }
                FoldCard(title: Text("Copy & paste")) {
                    Button {
                        UIPasteboard.general.string = fix.code
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                    } label: {
                        Label(LocalizedStringKey(copied ? "Copied" : "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    ScrollView(.horizontal) {
                        Text(fix.code)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .padding()
                    }
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 10))
                }
            }

            if !fix.steps.isEmpty {
                FoldCard(title: stepsTitle, startOpen: true) {
                    ForEach(Array(fix.steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1).").bold()
                            Text(step)
                        }
                        .font(.body)
                    }
                }
            }

            if isVerified {
                detail(Text("Checked before showing you"), items: fix.verification ?? [], icon: "checkmark.shield.fill", tint: .green)
            } else {
                detail(Text("Code withheld for your safety"), items: fix.problems ?? [], icon: "exclamationmark.shield.fill", tint: .orange)
            }
            detail(Text("Before you start"), items: fix.warnings ?? [], icon: "exclamationmark.triangle.fill", tint: .orange)
            detail(Text("Other options (not code)"), items: fix.alternatives ?? [], icon: "circle.fill", tint: .secondary)
            detail(Text("How to check it worked"), items: fix.verify ?? [], icon: "checkmark.circle", tint: .green)

            if !fix.summary.isEmpty {
                FoldCard(title: Text("Summary")) {
                    Text(fix.summary).font(.body).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var stepsTitle: Text {
        if let id = fix.platform, let name = SitePlatform.name(for: id) {
            return Text("\(L("Steps for")) \(name)")
        }
        return Text("Step by step")
    }

    @ViewBuilder
    private func detail(_ title: Text, items: [String], icon: String, tint: Color) -> some View {
        if !items.isEmpty {
            FoldCard(title: title) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: icon).foregroundStyle(tint).font(.footnote).padding(.top, 3)
                        Text(item).font(.body)
                    }
                }
            }
        }
    }
}
