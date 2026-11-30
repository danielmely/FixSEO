import SwiftUI

/// Sheet wrapper (used from Compare). Shows the same details screen as Results.
struct FixView: View {
    let scanId: String
    let check: SEOCheck
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CheckDetailView(scanId: scanId, check: check, showFix: true)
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
    let check: SEOCheck
    var showFix: Bool = true

    @State private var fix: FixResult?
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var percent = 0
    @State private var etaSeconds = 0
    @State private var stageLabel = "Starting"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if check.needsFix && showFix && fix == nil {
                    if loading {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: Double(percent), total: 100)
                                .progressViewStyle(.linear)
                            HStack {
                                Text("\(stageLabel)…").font(.subheadline.weight(.semibold))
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
                        Button {
                            Task { await load() }
                        } label: {
                            Text(errorMessage == nil ? "Fix" : "Try again")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }

                if let fix {
                    FixGuideView(fix: fix, check: check)
                }

                VStack(alignment: .leading, spacing: 14) {
                    InfoBlock(title: "What it is", text: check.what ?? "No description available.")
                    if let why = check.why, !why.isEmpty {
                        InfoBlock(title: "Why it matters", text: why)
                    }
                    InfoBlock(title: "What we found", text: check.detail)
                    if let pages = check.failingPages, pages.count > 1 {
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
    }

    private func load() async {
        loading = true
        errorMessage = nil
        percent = 0
        etaSeconds = 0
        stageLabel = "Starting"
        defer { loading = false }
        do {
            let jobId = try await APIClient.startFix(scanId: scanId, checkId: check.id)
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
                        if let err = st.error { errorMessage = err }
                        else if let result = st.result { fix = result }
                        else { errorMessage = "No result came back. Please try again." }
                        return
                    }
                } catch is CancellationError {
                    return
                } catch {
                    failures += 1   // tolerate a few dropped connections while polling
                    if failures >= 5 { throw error }
                }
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
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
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
