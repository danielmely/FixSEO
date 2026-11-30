import SwiftUI

struct FixView: View {
    let scanId: String
    let check: SEOCheck

    @Environment(\.dismiss) private var dismiss
    @State private var fix: FixResult?
    @State private var errorMessage: String?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(check.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if let fix {
                        if let page = fix.pageUrl, (check.failingPages?.count ?? 0) > 1, let path = URL(string: page)?.path {
                            Text("For page: \(path.isEmpty ? "/" : path)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        if !fix.summary.isEmpty {
                            Text(fix.summary).font(.body)
                        }

                        if !fix.steps.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Steps").font(.headline)
                                ForEach(Array(fix.steps.enumerated()), id: \.offset) { i, step in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("\(i + 1).").bold()
                                        Text(step)
                                    }
                                }
                            }
                        }

                        if !fix.code.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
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
                                if !fix.where.isEmpty {
                                    Text("Place it: \(fix.where)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                ScrollView(.horizontal) {
                                    Text(fix.code)
                                        .font(.system(.footnote, design: .monospaced))
                                        .textSelection(.enabled)
                                        .padding()
                                }
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    } else if let errorMessage {
                        VStack(spacing: 12) {
                            Text(errorMessage).foregroundStyle(.red)
                            Button("Try again") { Task { await load() } }
                                .buttonStyle(.bordered)
                        }
                    } else {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Writing your fix…").foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    }
                }
                .padding()
            }
            .navigationTitle(check.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        errorMessage = nil
        do {
            fix = try await APIClient.fix(scanId: scanId, checkId: check.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
