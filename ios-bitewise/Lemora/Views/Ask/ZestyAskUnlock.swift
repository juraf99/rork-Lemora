import SwiftUI
import RevenueCat

/// Ask after the 3 free questions: one plan, 50 questions a month (the server counts them).
struct ZestyAskUnlockCard: View {
    @Environment(AppStore.self) private var store
    var onUnlocked: () -> Void
    @State private var product: StoreProduct?
    @State private var busy = false
    @State private var message: String?

    static let productID = "app.lemora.ask.monthly"

    init(onUnlocked: @escaping () -> Void) {
        self.onUnlocked = onUnlocked
    }

    var body: some View {
        VStack(spacing: 14) {
            ZestyMascot(mood: .talking, size: 84, seedKey: "ask-unlock")
            Text("Unlock Zesty")
                .font(.bw(.title2)).foregroundStyle(BW.ink)
            Text("You've used your 3 free questions. Get 50 questions a month: recipes, deals, nutrition and more.")
                .font(.bw(.subheadline, weight: .regular)).foregroundStyle(BW.inkSecondary)
                .multilineTextAlignment(.center)
            Button { Task { await buy() } } label: {
                ZStack {
                    if busy {
                        ProgressView().tint(BW.ink)
                    } else {
                        Text(verbatim: product.map { lemoraL("Subscribe · %@/month", $0.localizedPriceString) }
                             ?? lemoraLocalized("Subscribe"))
                    }
                }
                .font(.bw(.headline)).foregroundStyle(BW.ink)
                .frame(maxWidth: .infinity).frame(height: 54)
                .background(BW.lemon, in: .capsule)
            }
            .buttonStyle(BWPressableStyle())
            .disabled(busy || product == nil)
            Button("Restore purchases") { Task { await restore() } }
                .font(.bw(.caption, weight: .semibold)).foregroundStyle(BW.inkSecondary)
                .disabled(busy)
            Text("Renews monthly. Cancel anytime in your App Store settings.")
                .font(.bw(.caption2, weight: .regular)).foregroundStyle(BW.inkSecondary)
                .multilineTextAlignment(.center)
            if let message {
                Text(verbatim: message)
                    .font(.bw(.caption, weight: .semibold)).foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .background(BW.card, in: .rect(cornerRadius: 28))
        .shadow(color: .black.opacity(0.12), radius: 24, y: 8)
        .padding(.horizontal, 24)
        .task {
            guard Purchases.isConfigured else { return }
            product = await Purchases.shared.products([Self.productID]).first
            store.track("zesty_ask_paywall_shown", [:])
        }
    }

    private func buy() async {
        guard let product, Purchases.isConfigured else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await Purchases.shared.purchase(product: product)
            if !result.userCancelled {
                store.track("zesty_ask_subscribed", [:])
                onUnlocked()
            }
        } catch {
            message = lemoraLocalized("The purchase didn't go through. Please try again.")
        }
    }

    private func restore() async {
        guard Purchases.isConfigured else { return }
        busy = true
        defer { busy = false }
        _ = try? await Purchases.shared.restorePurchases()
        onUnlocked()
    }
}
