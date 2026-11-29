import SwiftUI

/// Lemora onboarding v2: landing → questions → savings → loading → hard paywall → account → you're in.
/// Answers are kept on device while the user is a guest and saved to Supabase once signed in.
struct LemoraOnboardingView: View {
    @Environment(AppStore.self) private var store
    @State private var model: OnboardingModel

    init(entry: OnboardingModel.Entry = .signedOut) {
        _model = State(initialValue: OnboardingModel(entry: entry))
    }

    var body: some View {
        ZStack {
            OB.cream.ignoresSafeArea()
            screen
                .id(OnboardingModel.steps.contains(model.screen) ? "steps" : model.screen.rawValue)
                .transition(.opacity)
            if model.showMerge {
                OBMergeSheet()
                    .zIndex(2)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // Creators (typed "AD" once) can always go back, even from "Try for Free".
            // "#AD" gets its own row at the very top while they film.
            let showBack = model.isCreator && OnboardingModel.creatorBackScreens.contains(model.screen)
            let showAd = OB3AdBadge.visible(model)
            if showBack || showAd {
                ZStack {
                    if showAd { OB3AdBadge() }
                    if showBack {
                        HStack {
                            OBBackButton(size: 34) { model.creatorBack() }
                            Spacer()
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 2)
            }
        }
        .overlay {
            if model.partnerIntro {
                OB3PartnerIntro()
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: model.partnerIntro)
        .animation(.easeInOut(duration: 0.25), value: model.screen)
        .animation(.easeOut(duration: 0.25), value: model.showMerge)
        .sensoryFeedback(.selection, trigger: model.hapticKey)
        .sensoryFeedback(.impact(weight: .light), trigger: model.screen)
        .environment(model)
        .preferredColorScheme(.light)
        .onChange(of: model.location.state) { _, state in
            switch state {
            case .resolved(let code): model.applyDevicePostal(code)
            case .denied, .failed: model.locationFailed()
            default: break
            }
        }
        .onAppear {
            ZestyGaze.shared.start()
            store.track("onboarding_v2_viewed", ["screen": model.screen.rawValue])
            store.track("onboarding_screen_viewed", ["screen": model.screen.rawValue])
        }
        .onChange(of: model.screen) { _, screen in
            store.track("onboarding_screen_viewed", ["screen": screen.rawValue])
        }
        .task { await model.restoreRemoteAnswersIfNeeded() }
    }

    @ViewBuilder private var screen: some View {
        switch model.screen {
        case .landing: OBLandingScreen()
        case .signin: OBSignInScreen()
        case .hear, .goal, .weightAsk, .branch, .people, .diet, .allergies, .dislikes, .meals, .location, .stores, .budget, .strategy, .zip, .kitchen, .referral: OBStepScreen()
        case .finding: OB3FindingScreen()
        case .locked: OB3LockedScreen()
        case .thanks: OBThanksScreen()
        case .notif: OBNotifScreen()
        case .ready: OBReadyScreen()
        case .generating: OBGeneratingScreen()
        case .savings: OBSavingsScreen()
        case .reminder: OBReminderScreen()
        case .plan: OB3PlanScreen()
        case .account: OBAccountScreen()
        case .email: OBEmailScreen()
        case .verify: OBVerifyScreen()
        case .paywall: OBPaywallScreen()
        case .done: OBDoneScreen()
        }
    }
}
