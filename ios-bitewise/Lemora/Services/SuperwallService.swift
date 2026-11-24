import Foundation
import StoreKit
import SuperwallKit
import RevenueCat
import OSLog

/// Superwall draws Lemora's paywalls: the onboarding hard paywall and the upgrade paywalls inside the app
/// (unlimited swipes in Discover, a saved recipe, permanent saves in Saved). Their design, products, prices
/// and A/B tests are set on the Superwall dashboard, so they change without a new build.
///
/// RevenueCat stays the single source of truth for money. Superwall only decides which paywall to show and
/// hands every purchase and restore straight back to RevenueCat through `LemoraPurchaseController`, so the
/// `lemora_pro` entitlement keeps deciding what is unlocked.
///
/// Every placement carries the person's creator code (lemoraapp.com/r/CODE, pasted in onboarding) as the
/// `creator_code` parameter and user attribute, so a campaign can give creator-code users their own paywall.
///
/// The app's own paywall screens are the floor:
/// - Hard paywall: the native screen stays underneath Superwall's. Closing Superwall's paywall lands back on
///   it, never past it, and nothing in the app opens until `lemora_pro` is active.
/// - In-app placements: when Superwall has nothing to show (no live campaign, no matching audience, or an
///   error), the native `PaywallView` opens instead. Nothing breaks before the campaigns are built.
enum SuperwallService {
    /// Placement names. Each one is a placement to add to a campaign on the Superwall dashboard.
    enum Placement: String {
        case onboardingPaywall = "onboarding_paywall"
        case unlimitedSwipes = "unlimited_swipes"
        case recipeLocked = "recipe_locked"
        case savedLocked = "saved_locked"
    }

    /// Public SDK key. Safe to ship: it can only fetch paywalls and report events.
    private static let apiKey = "pk_e6x03R7MJXn5ajRgE5nF2"
    private static let controller = LemoraPurchaseController()
    private static let logger = Logger(subsystem: "app.lemora", category: "superwall")

    /// The app's subscription state, so a purchase made on a Superwall paywall unlocks the app right away.
    private(set) static weak var subscription: SubscriptionService?

    /// Call once on launch, before `Purchases.configure`. `startSyncing()` follows it.
    static func configure() {
        Superwall.configure(apiKey: apiKey, purchaseController: controller)
        syncCreatorCode()
    }

    /// Keeps Superwall's view of the subscription in step with RevenueCat's.
    /// RevenueCat must already be configured.
    static func startSyncing() {
        controller.syncSubscriptionStatus()
    }

    static func attach(_ service: SubscriptionService) {
        subscription = service
    }

    /// Ties Superwall to the signed-in Clerk user, the same id RevenueCat and PostHog use.
    static func identify(userId: String) {
        let id = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, Superwall.isInitialized else { return }
        Superwall.shared.identify(userId: id)
        syncCreatorCode()
    }

    static func reset() {
        guard Superwall.isInitialized else { return }
        Superwall.shared.reset()
    }

    /// Puts the creator code on the Superwall user. Campaign audiences can filter on `user.creator_code`,
    /// and a paywall can show it with `{{ user.creator_code }}`.
    static func syncCreatorCode() {
        guard Superwall.isInitialized, let code = CreatorCode.saved else { return }
        let attributes: [String: Any?] = ["creator_code": code]
        Superwall.shared.setUserAttributes(attributes)
    }

    /// Shows the Superwall paywall for `placement`.
    ///
    /// `fallback` runs only when Superwall has nothing to show (no live campaign, no matching audience, or a
    /// presentation error) and the person still is not subscribed. It never runs after Superwall showed a
    /// paywall, so closing that paywall does not open a second one, and it never runs after a purchase.
    @MainActor
    static func register(
        _ placement: Placement,
        params: [String: Any]? = nil,
        fallback: @escaping () -> Void
    ) {
        guard Superwall.isInitialized else {
            fallback()
            return
        }
        syncCreatorCode()
        var allParams = params ?? [:]
        if let code = CreatorCode.saved { allParams["creator_code"] = code }

        let state = PresentationState()
        let handler = PaywallPresentationHandler()
        handler.onPresent { _ in
            Task { @MainActor in state.presented = true }
        }
        handler.onError { _ in
            Task { @MainActor in
                logger.error("Superwall could not present \(placement.rawValue, privacy: .public)")
                state.fallBackOnce(fallback)
            }
        }
        Superwall.shared.register(placement: placement.rawValue, params: allParams, handler: handler) {
            Task { @MainActor in
                // Superwall showed its paywall: it was bought, or closed. Either way, no second paywall.
                if state.presented { return }
                if case .active = Superwall.shared.subscriptionStatus { return }
                state.fallBackOnce(fallback)
            }
        }
    }

    /// What happened to one presentation, shared by the handler callbacks and the feature block.
    private final class PresentationState {
        var presented = false
        private var fellBack = false

        func fallBackOnce(_ fallback: () -> Void) {
            guard !fellBack, !presented else { return }
            fellBack = true
            fallback()
        }
    }
}

/// Hands Superwall's purchases and restores to RevenueCat, and mirrors RevenueCat's entitlements back into
/// `Superwall.shared.subscriptionStatus`. Follows Superwall's own RevenueCat purchase controller (SuperwallKit 4.x).
final class LemoraPurchaseController: PurchaseController {
    private enum ControllerError: LocalizedError {
        case sk2ProductNotFound

        var errorDescription: String? {
            "Superwall did not pass a StoreKit 2 product to purchase."
        }
    }

    /// Mirrors RevenueCat's active entitlements, merged with any web entitlements Superwall knows about.
    func syncSubscriptionStatus() {
        guard Purchases.isConfigured else { return }
        Task { [weak self] in
            for await customerInfo in Purchases.shared.customerInfoStream {
                self?.publish(Self.entitlements(of: customerInfo))
            }
        }
        // Web purchases are granted by Superwall, not RevenueCat, so re-merge whenever they change.
        Task { [weak self] in
            for await _ in Superwall.shared.customerInfoStream {
                guard let info = try? await Purchases.shared.customerInfo() else { continue }
                self?.publish(Self.entitlements(of: info))
            }
        }
    }

    private static func entitlements(of customerInfo: RevenueCat.CustomerInfo) -> Set<SuperwallKit.Entitlement> {
        Set(customerInfo.entitlements.activeInCurrentEnvironment.keys.map { SuperwallKit.Entitlement(id: $0) })
    }

    @MainActor
    private func publish(_ revenueCatEntitlements: Set<SuperwallKit.Entitlement>) {
        let all = revenueCatEntitlements.union(Superwall.shared.entitlements.web)
        Superwall.shared.subscriptionStatus = all.isEmpty ? .inactive : .active(all)
    }

    @MainActor
    func purchase(product: SuperwallKit.StoreProduct) async -> SuperwallKit.PurchaseResult {
        do {
            guard let sk2Product = product.sk2Product else { throw ControllerError.sk2ProductNotFound }
            let storeProduct = RevenueCat.StoreProduct(sk2Product: sk2Product)
            let wasActive = SuperwallService.subscription?.hasActiveSubscription ?? false
            let result = try await Purchases.shared.purchase(product: storeProduct)
            if result.userCancelled { return .cancelled }
            await SuperwallService.subscription?.recordSuperwallPurchase(
                result.customerInfo,
                productId: storeProduct.productIdentifier,
                wasActive: wasActive)
            return .purchased
        } catch let error as RevenueCat.ErrorCode {
            if error == .purchaseCancelledError { return .cancelled }
            return error == .paymentPendingError ? .pending : .failed(error)
        } catch {
            return .failed(error)
        }
    }

    @MainActor
    func restorePurchases() async -> SuperwallKit.RestorationResult {
        do {
            _ = try await Purchases.shared.restorePurchases()
            return .restored
        } catch {
            return .failed(error)
        }
    }
}
