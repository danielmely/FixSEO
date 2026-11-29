import SwiftUI

struct SplashView: View {
    @Environment(\.colorScheme) private var scheme
    @State private var progress: CGFloat = 0

    private let total = 2.5

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 32) {
                Spacer()
                Image(scheme == .dark ? "FixSEOLogoDark" : "FixSEOLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 260, height: 260)
                Spacer()
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.gray.opacity(0.25))
                    GeometryReader { geo in
                        Capsule()
                            .fill(Color(red: 0.25, green: 0.74, blue: 0.03))
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 8)
                .padding(.horizontal, 48)
                .padding(.bottom, 80)
            }
        }
        .task { await runBar() }
    }

    // Total time is always 2.5s, but the speed pattern is random every launch:
    // the bar surges, slows and stalls at different points.
    private func runBar() async {
        let steps = Int.random(in: 4...7)
        var stops = (0..<(steps - 1)).map { _ in CGFloat.random(in: 0.05...0.95) }.sorted()
        stops.append(1)
        let weights = (0..<steps).map { _ in Double.random(in: 0.3...1.7) }
        let sum = weights.reduce(0, +)
        for (i, target) in stops.enumerated() {
            let d = total * weights[i] / sum
            withAnimation(.linear(duration: d)) { progress = target }
            try? await Task.sleep(nanoseconds: UInt64(d * 1_000_000_000))
        }
    }
}
