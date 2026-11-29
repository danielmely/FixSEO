import SwiftUI

@main
struct FixSEOApp: App {
    @State private var showSplash = true
    @AppStorage("isNightMode") private var isNightMode = false
    @StateObject private var store = HistoryStore()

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
            .task {
                // Mandatory 2.5 second splash
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                withAnimation(.easeOut(duration: 0.3)) { showSplash = false }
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
