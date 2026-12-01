import SwiftUI

/// Onboarding v2 (landing → questions → plan → Clerk account → paywall → You're in!) → app.
struct ContentView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash: Bool = true

    private enum Route: Equatable { case onboarding, checking, paywall, app }

    private var route: Route {
        if !store.data.onboardingComplete || !store.isSignedIn { return .onboarding }
        if !store.subscription.hasCheckedEntitlements { return .checking }
        if !store.isPremium { return .paywall }
        return .app
    }

    var body: some View {
        #if DEBUG
        if let mode = StreakDemoView.launchMode { StreakDemoView(mode: mode) } else { app }
        #else
        app
        #endif
    }

    private var app: some View {
        ZStack {
            BW.canvas.ignoresSafeArea()

            Group {
                switch route {
                case .onboarding:
                    LemoraOnboardingView(entry: store.isSignedIn ? .signedIn : .signedOut)
                        .id("onboarding")
                case .checking:
                    SubscriptionStatusView()
                case .paywall:
                    LemoraOnboardingView(entry: .lapsed)
                        .id("paywall")
                case .app:
                    MainTabView()
                }
            }
            .transition(.opacity)

            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: route)
        .task {
            let shownAt = ContinuousClock.now
            await store.bootstrap()
            // A member landing on Discover gets a short head start on its first photos (1.5 s at most), so swiping
            // starts smooth. The photos keep loading after that. Onboarding and the paywall never wait for photos.
            if route == .app {
                let firstPhotos = store.discoverQueue.prefix(6).compactMap { URL(string: $0.recipe.imageName) }.filter { $0.scheme == "https" }
                await RemoteImagePipeline.shared.preload(firstPhotos, timeout: .milliseconds(1500))
            }
            // At least 0.8 s on screen, so the logo never just flashes.
            let elapsed = ContinuousClock.now - shownAt
            if elapsed < .milliseconds(800) { try? await Task.sleep(for: .milliseconds(800) - elapsed) }
            withAnimation(.easeOut(duration: 0.4)) { showSplash = false }
        }
        .onChange(of: store.subscription.hasActiveSubscription) { _, _ in
            store.onSubscriptionChanged()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !showSplash { Task { await store.refreshDealsIfStale() } }
        }
    }
}

private struct SubscriptionStatusView: View {
    var body: some View {
        VStack(spacing: 16) {
            ProgressView().tint(BW.ink)
            Text("Checking your subscription…")
                .font(.bw(.subheadline, weight: .semibold))
                .foregroundStyle(BW.inkSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BW.canvas)
        .accessibilityElement(children: .combine)
    }
}

struct SplashView: View {
    @State private var appear: Bool = false

    var body: some View {
        ZStack {
            BW.canvas.ignoresSafeArea()
            VStack(spacing: 12) {
                ZestView(pose: .wave, size: 130)
                    .scaleEffect(appear ? 1 : 0.8)
                LemoraWordmark(size: 46)
            }
            .opacity(appear ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { appear = true }
        }
    }
}
