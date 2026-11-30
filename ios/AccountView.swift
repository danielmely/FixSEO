import SwiftUI
import AuthenticationServices

struct AccountView: View {
    @EnvironmentObject private var store: HistoryStore
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("saveHistory") private var saveHistory = true
    @AppStorage("autoSave") private var autoSave = false
    @AppStorage("weeklyCheckups") private var weeklyCheckups = true
    @AppStorage("notifyChanges") private var notifyChanges = true
    @AppStorage("isNightMode") private var isNightMode = false
    @AppStorage("appLanguage") private var appLanguage = "en"
    @EnvironmentObject private var auth: AuthManager
    @ObservedObject private var pro = StoreManager.shared
    @State private var showPaywall = false
    @State private var confirmDelete = false
    @Environment(\.openURL) private var openURL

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
            Section {
                if auth.isSignedIn {
                    Label("Signed in with Apple", systemImage: "checkmark.icloud.fill")
                        .foregroundStyle(.green)
                    Button("Sync now") { Task { await auth.pullAndMerge() } }
                    Button("Sign out") { auth.signOut() }
                    Button("Delete my account", role: .destructive) { confirmDelete = true }
                } else {
                    SignInWithAppleButton(.signIn, onRequest: { auth.prepare($0) }, onCompletion: { r in
                        Task { await auth.handle(r) }
                    })
                    .signInWithAppleButtonStyle(isNightMode ? .white : .black)
                    .frame(height: 46)
                }
                if auth.busy { ProgressView() }
                if let s = auth.status { Text(s).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("Sign in")
            } footer: {
                Text("Optional. Sign in to keep your history, saved websites and settings, and use them on your other devices. You can scan and use the app without an account.")
            }

            Section("FixSEO Pro") {
                if pro.isPro {
                    Label("Fix is unlocked", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    Button("Manage subscription") {
                        if let u = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(u) }
                    }
                } else {
                    Text("Scanning is free. Fix needs FixSEO Pro: $4.99 per month or $99.99 once.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Unlock Fix") { showPaywall = true }
                }
                Button("Restore Purchases") { Task { await pro.restore() } }
                if let m = pro.message { Text(m).font(.footnote).foregroundStyle(.secondary) }
            }

            Section("Language") {
                Picker("Default language", selection: $appLanguage) {
                    Text("English").tag("en")
                    Text("Español").tag("es")
                    Text("Français").tag("fr")
                }
                Text("Applies to the app and to the fixes we write for you. Check names and descriptions from the scan are still in English for now.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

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
                Text("Your data is stored on this device. If you sign in with Apple, a copy is also saved to your account so you can use it on other devices.")
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { exportURL = store.exportFileURL() }
        .onChange(of: store.history) { _, _ in exportURL = store.exportFileURL() }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .alert("Delete your account?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await auth.deleteAccount() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes your account and the copy of your data in the cloud. Data on this device is kept.")
        }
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
