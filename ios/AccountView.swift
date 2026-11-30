import SwiftUI

struct AccountView: View {
    @EnvironmentObject private var store: HistoryStore
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("saveHistory") private var saveHistory = true
    @AppStorage("autoSave") private var autoSave = false
    @AppStorage("weeklyCheckups") private var weeklyCheckups = true
    @AppStorage("notifyChanges") private var notifyChanges = true
    @AppStorage("isNightMode") private var isNightMode = false

    @State private var exportURL: URL?
    @State private var confirm: Action?

    enum Action: String, Identifiable {
        case recent, sites, reset
        var id: String { rawValue }
        var title: String {
            switch self {
            case .recent: return "Clear recent searches?"
            case .sites: return "Remove all saved websites?"
            case .reset: return "Delete ALL data and settings?"
            }
        }
        var message: String {
            switch self {
            case .recent: return "Score history for your saved websites is kept."
            case .sites: return "Saved websites and their score history will be removed."
            case .reset: return "This clears history, saved websites and settings on this device."
            }
        }
    }

    var body: some View {
        Form {
            Section("Profile") {
                HStack {
                    Text("Display name")
                    TextField("Your name", text: $displayName)
                        .multilineTextAlignment(.trailing)
                }
            }

            Section("Saved settings") {
                Toggle("Save recent searches", isOn: $saveHistory)
                Toggle("Auto-add scans to Your Websites", isOn: $autoSave)
                Toggle("Notify me of score changes (±5 points)", isOn: $notifyChanges)
                    .onChange(of: notifyChanges) { _, on in if on { Notifier.requestPermission() } }
                Toggle("Weekly checkups", isOn: $weeklyCheckups)
                    .onChange(of: weeklyCheckups) { _, on in if on { Notifier.requestPermission() } }
                Toggle("Night mode", isOn: $isNightMode)
            }

            Section {
                Text("Weekly checkups re-scan your saved websites every 7 days and alert you if a score moves 5+ points (when \"Notify me\" is on).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("\(store.history.count) saved scan\(store.history.count == 1 ? "" : "s") · \(store.sites.count) website\(store.sites.count == 1 ? "" : "s") tracked")
                    .foregroundStyle(.secondary)
                if let exportURL {
                    ShareLink(item: exportURL) { Label("Export my data", systemImage: "square.and.arrow.up") }
                }
                Button("Clear recent searches") { confirm = .recent }
                Button("Clear Your Websites") { confirm = .sites }
                Button("Reset everything", role: .destructive) { confirm = .reset }
            } header: {
                Text("Your data")
            } footer: {
                Text("Your data is stored on this device only. Sign-in and cloud sync aren't set up yet.")
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { exportURL = store.exportFileURL() }
        .onChange(of: store.history) { _, _ in exportURL = store.exportFileURL() }
        .alert(item: $confirm) { action in
            Alert(title: Text(action.title),
                  message: Text(action.message),
                  primaryButton: .destructive(Text("Delete")) {
                      switch action {
                      case .recent: store.clearRecent()
                      case .sites: store.clearSites()
                      case .reset: store.resetAll()
                      }
                  },
                  secondaryButton: .cancel())
        }
    }
}
