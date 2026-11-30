import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: HistoryStore
    @AppStorage("isNightMode") private var isNightMode = false
    @Environment(\.colorScheme) private var scheme

    @State private var path: [Route] = []
    @State private var urlText = ""
    @State private var platformChoice = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var tab = 0   // 0 = Recent Searches, 1 = Your Websites

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geo in
                VStack(spacing: 16) {
                // Top half: logo + big history card
                VStack(spacing: 10) {
                    Image(scheme == .dark ? "FixSEOLogoDark" : "FixSEOLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: min(220, geo.size.height * 0.27))
                    historyCard
                }
                .frame(maxHeight: .infinity, alignment: .bottom)

                // Centered search bar
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("yourwebsite.com", text: $urlText)
                            .multilineTextAlignment(.center)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .submitLabel(.go)
                            .onSubmit { scan(urlText, useSelection: true) }
                            .padding(14)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                        Button { scan(urlText, useSelection: true) } label: {
                            Group {
                                if isLoading { ProgressView().tint(.white) } else { Text("Scan").bold() }
                            }
                            .frame(width: 64, height: 48)
                            .background(urlText.trimmingCharacters(in: .whitespaces).isEmpty || isLoading ? Color.gray : Color.blue,
                                        in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(.white)
                        }
                        .disabled(urlText.trimmingCharacters(in: .whitespaces).isEmpty || isLoading)
                    }
                    Picker("What kind of site do you use?", selection: $platformChoice) {
                        Text("Select your site type").tag("")
                        ForEach(SitePlatform.all) { p in Text(p.name).tag(p.id) }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                    .onChange(of: urlText) { _, new in
                        let host = HistoryStore.host(of: new.contains("://") ? new : "https://" + new)
                        if let saved = store.platforms[host] { platformChoice = saved }
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                }

                // Bottom half: Top Ranked + Account
                HStack(spacing: 12) {
                    tile(icon: "trophy.fill", color: .orange, title: "Top Ranked", subtitle: "Top 50 best SEO sites") {
                        path.append(.top)
                    }
                    tile(icon: "person.crop.circle.fill", color: .blue, title: "Account", subtitle: "Data, history & settings") {
                        path.append(.account)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
                .padding(.horizontal)
                .padding(.bottom)
                .frame(width: geo.size.width, height: geo.size.height)   // fixed page: only the Recent Searches list scrolls
            }
            .ignoresSafeArea(.keyboard)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { path.append(.alerts) } label: {
                        Image(systemName: store.unreadCount > 0 ? "bell.badge.fill" : "bell.fill")
                            .foregroundStyle(store.unreadCount > 0 ? Color.red : Color.accentColor)
                            .overlay(alignment: .topTrailing) {
                                if store.unreadCount > 0 {
                                    Text("\(store.unreadCount)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Color.red, in: Capsule())
                                        .offset(x: 10, y: -8)
                                }
                            }
                    }
                    .accessibilityLabel("Alerts")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation { isNightMode.toggle() }
                    } label: {
                        Image(systemName: isNightMode ? "sun.max.fill" : "moon.fill")
                            .foregroundStyle(isNightMode ? .yellow : .indigo)
                    }
                    .accessibilityLabel(isNightMode ? "Switch to day mode" : "Switch to night mode")
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .results(let r, let fixes): ResultsView(result: r, showFixes: fixes)
                case .site(let host): WebsiteDetailView(host: host, onRescan: { scan($0) })
                case .top: TopRankedView(onScan: { scan($0, fixes: false) })
                case .account: AccountView()
                case .compare(let url): CompareView(initialURL: url)
                case .alerts: AlertsView(onOpen: { path.append(.site($0)) })
                }
            }
        }
    }

    // MARK: - History card (Recent Searches / Your Websites)

    private var historyCard: some View {
        VStack(spacing: 10) {
            Picker("", selection: $tab) {
                Text("Recent Searches").tag(0)
                Text("Your Websites").tag(1)
            }
            .pickerStyle(.segmented)

            Group {
                if tab == 0 {
                    recentRows
                } else {
                    ScrollView { LazyVStack(spacing: 0) { siteRows } }
                }
            }
            .frame(height: 150)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder private var recentRows: some View {
        let list = store.recent()
        if list.isEmpty {
            ScrollView { emptyText("No searches yet. Scan a site below to get started.") }
        } else {
            // List (not a plain stack) so each row can be swiped right-to-left to delete
            List {
                ForEach(list) { r in
                    Button { scan(r.url) } label: {
                        rowLabel(title: r.host, subtitle: relativeDate(r.date), score: r.overall)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            withAnimation { store.deleteRecent(r.host) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder private var siteRows: some View {
        if store.sites.isEmpty {
            emptyText("No saved websites yet. Scan a site and tap the star to track its score.")
        } else {
            ForEach(store.sites, id: \.self) { host in
                let recs = store.records(for: host)
                row(title: host,
                    subtitle: recs.isEmpty ? L("Not scanned yet") : "\(recs.count) scan\(recs.count == 1 ? "" : "s") · last \(relativeDate(recs[0].date))",
                    score: recs.first?.overall) { path.append(.site(host)) }
            }
        }
    }

    private func emptyText(_ s: LocalizedStringKey) -> some View {
        Text(s)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .padding(.horizontal, 12)
    }

    private func rowLabel(title: String, subtitle: String, score: Int?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            Spacer()
            if let score { ScoreBadge(score: score) }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func row(title: String, subtitle: String, score: Int?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rowLabel(title: title, subtitle: subtitle, score: score)
        }
        .buttonStyle(.plain)
        Divider()
    }

    private func tile(icon: String, color: Color, title: LocalizedStringKey, subtitle: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.title).foregroundStyle(color)
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Scanning

    /// `fixes: false` opens the results view-only (used for Top Ranked sites, which aren't the user's own).
    private func scan(_ url: String, fixes: Bool = true, useSelection: Bool = false) {
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !isLoading else { return }
        errorMessage = nil
        isLoading = true
        Task {
            do {
                let r = try await APIClient.analyze(url: trimmed)
                if fixes && useSelection && !platformChoice.isEmpty {
                    store.platforms[HistoryStore.host(of: r.url)] = platformChoice
                }
                store.record(r)
                path.append(.results(r, fixes: fixes))
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}
