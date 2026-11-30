import SwiftUI

struct AlertsView: View {
    let onOpen: (String) -> Void
    @EnvironmentObject private var store: HistoryStore
    @AppStorage("weeklyCheckups") private var weekly = true
    @State private var isChecking = false
    @State private var note: String?

    var body: some View {
        List {
            Section {
                Button {
                    check()
                } label: {
                    HStack {
                        Label("Check my websites now", systemImage: "arrow.clockwise")
                        if isChecking { Spacer(); ProgressView() }
                    }
                }
                .disabled(isChecking)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let note { Text(note) }
                    Text(weekly
                         ? "Your saved websites are re-checked every 7 days. You'll get an alert if a score moves 5+ points."
                         : "Weekly checkups are off. Turn them on in Account.")
                    if let last = store.lastCheck { Text("Last check: \(relativeDate(last))") }
                }
            }

            Section("Alerts") {
                if store.alerts.isEmpty {
                    Text("No alerts yet. Save a website with the star button and we'll watch its score.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.alerts) { a in
                    Button {
                        store.markRead(a.id)
                        onOpen(a.host)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(a.read ? Color.clear : Color.blue)
                                .frame(width: 8, height: 8)
                                .padding(.top, 6)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(a.new > a.old ? "📈" : "📉") \(a.host) \(a.new > a.old ? L("improved") : L("dropped")): \(a.old) → \(a.new)")
                                    .font(.subheadline.weight(a.read ? .regular : .semibold))
                                    .foregroundStyle(.primary)
                                Text(relativeDate(a.date) + (a.new > a.old ? " · " + L("nice work") : " · " + L("tap to see what changed")))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.alerts.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear") { store.clearAlerts() }
                }
            }
        }
    }

    private func check() {
        guard !store.sites.isEmpty else {
            note = "Save a website first (tap the star on a results page)."
            return
        }
        isChecking = true
        note = nil
        Task {
            let r = await store.runCheckups(manual: true)
            note = "Checked \(r.checked) website\(r.checked == 1 ? "" : "s"), \(r.changed) change\(r.changed == 1 ? "" : "s") found."
            isChecking = false
        }
    }
}
