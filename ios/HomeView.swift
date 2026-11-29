import SwiftUI

struct HomeView: View {
    @State private var urlText = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var result: ScanResult?
    @AppStorage("isNightMode") private var isNightMode = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(scheme == .dark ? "FixSEOLogoDark" : "FixSEOLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 220, height: 220)
            Text("Enter your website to score it on On-Page, Technical, Off-Page and Local SEO, then fix what's wrong.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            TextField("yourwebsite.com", text: $urlText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding()
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)
                .onSubmit(scan)

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }

            Button(action: scan) {
                HStack {
                    if isLoading { ProgressView().tint(.white) }
                    Text(isLoading ? "Scanning…" : "Scan My Site")
                        .bold()
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(urlText.isEmpty || isLoading ? Color.gray : Color.blue, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)
            }
            .disabled(urlText.trimmingCharacters(in: .whitespaces).isEmpty || isLoading)
            .padding(.horizontal)

            Spacer()
            Spacer()
        }
        .navigationDestination(item: $result) { r in
            ResultsView(result: r)
        }
        .toolbar {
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
    }

    private func scan() {
        guard !isLoading else { return }
        errorMessage = nil
        isLoading = true
        Task {
            do {
                result = try await APIClient.analyze(url: urlText)
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}

extension ScanResult: Hashable {
    static func == (l: ScanResult, r: ScanResult) -> Bool { l.scanId == r.scanId }
    func hash(into h: inout Hasher) { h.combine(scanId) }
}
