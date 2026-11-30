import SwiftUI
import UserNotifications

@main
struct FixSEOApp: App {
    @State private var showSplash = true
    @AppStorage("isNightMode") private var isNightMode = false
    @AppStorage("appLanguage") private var appLanguage = "en"
    @StateObject private var store = HistoryStore.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        CheckupScheduler.register()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                HomeView()
                    .environmentObject(store)
                if showSplash {
                    SplashView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .preferredColorScheme(isNightMode ? .dark : .light)
            .environment(\.locale, Locale(identifier: appLanguage))
            .environmentObject(AuthManager.shared)
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { CheckupScheduler.schedule() }
                if phase == .active && !showSplash { Task { await store.runCheckups() } }
            }
            .task {
                _ = StoreManager.shared   // starts listening for purchases right away
                // Mandatory 2.5 second splash
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                withAnimation(.easeOut(duration: 0.3)) { showSplash = false }
                await store.runCheckups()   // weekly catch-up for saved websites
            }
        }
    }
}

func scoreColor(_ score: Int) -> Color {
    switch score {
    case 80...: return .green
    case 50..<80: return .orange
    default: return .red
    }
}

struct ScoreRing: View {
    let score: Int
    var size: CGFloat = 70
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(Color.gray.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(score) / 100)
                .stroke(scoreColor(score), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score)")
                .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
        }
        .frame(width: size, height: size)
    }
}
