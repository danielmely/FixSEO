import SwiftUI

struct SplashView: View {
    @State private var progress: CGFloat = 0

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            VStack(spacing: 32) {
                Spacer()
                Image("FixSEOLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 260, height: 260)
                Spacer()
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.gray.opacity(0.2))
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
        .onAppear {
            withAnimation(.linear(duration: 2.5)) { progress = 1 }
        }
    }
}
