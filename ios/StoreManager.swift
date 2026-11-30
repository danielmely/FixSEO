import SwiftUI
import StoreKit

/// Where your Privacy Policy and Terms of Use live. Apple requires both for subscriptions. Fill these in before you submit.
enum Legal {
    static let privacyURL = ""   // e.g. "https://yourdomain.com/privacy"
    static let termsURL = ""     // e.g. "https://yourdomain.com/terms"
}

/// FixSEO Pro: the Fix button needs either the monthly subscription or the lifetime purchase.
@MainActor
final class StoreManager: ObservableObject {
    static let shared = StoreManager()

    // These must match the product IDs you create in App Store Connect (and in FixSEO.storekit for testing).
    static let monthlyID = "com.fixseo.pro.monthly"
    static let lifetimeID = "com.fixseo.pro.lifetime"

    @Published private(set) var isPro = false
    @Published private(set) var monthly: Product?
    @Published private(set) var lifetime: Product?
    @Published private(set) var loadingProducts = false
    @Published var busy = false
    @Published var message: String?

    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    deinit { updates?.cancel() }

    func loadProducts() async {
        loadingProducts = true
        defer { loadingProducts = false }
        do {
            let products = try await Product.products(for: [Self.monthlyID, Self.lifetimeID])
            monthly = products.first { $0.id == Self.monthlyID }
            lifetime = products.first { $0.id == Self.lifetimeID }
            if monthly == nil && lifetime == nil {
                message = "Prices couldn't be loaded. Check your connection and try again."
            }
        } catch {
            message = "Prices couldn't be loaded. Check your connection and try again."
        }
    }

    func refreshEntitlements() async {
        var pro = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result,
               [Self.monthlyID, Self.lifetimeID].contains(t.productID),
               t.revocationDate == nil {
                pro = true
            }
        }
        isPro = pro
    }

    func buy(_ product: Product) async {
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                switch result {
                case .verified(let t):
                    await t.finish()
                    await refreshEntitlements()
                case .unverified:
                    message = "We couldn't verify that purchase with Apple. You weren't charged for anything unverified."
                }
            case .pending:
                message = "Your purchase is waiting for approval."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "The purchase didn't go through. Please try again."
        }
    }

    func restore() async {
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if !isPro { message = "No previous purchase was found for this Apple ID." }
        } catch {
            message = "Couldn't restore purchases right now. Please try again."
        }
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        if case .verified(let t) = result { await t.finish() }
        await refreshEntitlements()
    }
}

// MARK: - Paywall

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var pro = StoreManager.shared
    @State private var choice: Plan = .lifetime

    enum Plan { case monthly, lifetime }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.accentColor)
                        .padding(.top, 8)
                    Text("Unlock Fix")
                        .font(.largeTitle.bold())
                    Text("Scanning any website is always free. FixSEO Pro writes the fix for you.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 10) {
                        feature("Copy-and-paste fixes written for your page")
                        feature("Every fix is checked for errors before you see it")
                        feature("Step-by-step guide with where to put the code")
                        feature("Recheck after you fix it to see your new score")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    planCard(.lifetime, title: "Lifetime", product: pro.lifetime, suffix: "one time",
                             note: "Pay once, keep it forever")
                    planCard(.monthly, title: "Monthly", product: pro.monthly, suffix: "per month",
                             note: "Cancel any time")

                    Button {
                        let p = choice == .lifetime ? pro.lifetime : pro.monthly
                        if let p { Task { await pro.buy(p) } }
                    } label: {
                        HStack {
                            if pro.busy { ProgressView().tint(.white) }
                            Text(LocalizedStringKey(choice == .lifetime ? "Buy Lifetime" : "Subscribe Monthly")).font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(pro.busy || (choice == .lifetime ? pro.lifetime : pro.monthly) == nil)

                    if pro.monthly == nil && pro.lifetime == nil && !pro.loadingProducts {
                        Button("Try loading prices again") { Task { await pro.loadProducts() } }
                            .font(.footnote)
                    }

                    if let m = pro.message {
                        Text(m).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    }

                    Button("Restore Purchases") { Task { await pro.restore() } }
                        .font(.subheadline)
                        .disabled(pro.busy)

                    legalText
                }
                .padding()
            }
            .navigationTitle("FixSEO Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } }
            }
            .onChange(of: pro.isPro) { _, now in if now { dismiss() } }
        }
    }

    private func feature(_ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text(text).font(.subheadline)
        }
    }

    private func planCard(_ plan: Plan, title: LocalizedStringKey, product: Product?, suffix: LocalizedStringKey, note: LocalizedStringKey) -> some View {
        Button { choice = plan } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(product?.displayPrice ?? "…").font(.title3.bold())
                    Text(suffix).font(.caption).foregroundStyle(.secondary)
                }
                Image(systemName: choice == plan ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(Color.accentColor)
                    .padding(.leading, 6)
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(choice == plan ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private var legalText: some View {
        VStack(spacing: 8) {
            Text("The monthly subscription renews automatically each month until you cancel. Payment is charged to your Apple ID at confirmation of purchase. You can cancel at least 24 hours before the end of the period in your Apple ID settings. The lifetime option is a one-time purchase.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                if let u = URL(string: Legal.termsURL), !Legal.termsURL.isEmpty { Link("Terms of Use", destination: u) }
                if let u = URL(string: Legal.privacyURL), !Legal.privacyURL.isEmpty { Link("Privacy Policy", destination: u) }
            }
            .font(.caption)
        }
    }
}
