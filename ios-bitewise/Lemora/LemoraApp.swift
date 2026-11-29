import SwiftUI
import ClerkKit
import RevenueCat
import SideShift

@main
struct LemoraApp: App {
    @State private var store: AppStore = AppStore()
    @State private var auth: AuthManager = AuthManager()

    init() {
        AppLanguage.bootstrap()
        LemoraFont.registerAll()
        Analytics.start()
        Clerk.configure(publishableKey: "pk_live_Y2xlcmsubGVtb3JhYXBwLmNvbSQ")
        // Superwall draws the paywalls and hands every purchase to RevenueCat,
        // so it is configured first, with RevenueCat as its purchase controller.
        // CI screenshots (Debug only) skip the purchase SDKs: the simulator has no Apple Account and would ask for one.
        guard !Self.screenshotMode else { return }
        // SideShift credits a creator for the installs and App Store purchases their link or code brought.
        // No tracking prompt: identify() is not used (Jules's choice, Nov 29), so nothing waits for it.
        SideShift.configure(appKey: "ss_pixel_4AbzZMlivnqpT2kl8BxHST_Whzb5yqR4")
        SuperwallService.configure()
        // RevenueCat handles purchases, restores and the `lemora_pro` entitlement.
        Purchases.configure(
            with: Configuration.Builder(withAPIKey: "appl_YFWfbULaxOsXSygRqTzkYwezqIk")
                .with(storeKitVersion: .storeKit2)
                .build()
        )
        // Needs RevenueCat configured: mirrors its entitlements into Superwall.
        SuperwallService.startSyncing()
    }

    private static var screenshotMode: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "LemoraOBScreen") != nil
        #else
        return false
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                // In-app language: the whole UI is rebuilt when it changes.
                .environment(\.locale, LanguageState.shared.current.locale)
                .id(LanguageState.shared.current)
                .environment(store)
                .environment(auth)
                .environment(Clerk.shared)
                .preferredColorScheme(.light)
                .tint(BW.ink)
                // A creator's link opens the app (universal link on lemoraapp.com, ?ss=...&ss_click=...).
                .onOpenURL { url in _ = SideShift.handle(url) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { _ = SideShift.handle(url) }
                }
                .task {
                    await SupabaseService.shared.verifyConnection()
                }
        }
    }
}
