import SwiftUI
import ClerkKit
import CoreLocation
import UserNotifications

/// Answers collected by the v2 onboarding. Codable so a guest can resume, and stored as-is in Supabase.
nonisolated struct OnboardingAnswers: Codable, Hashable, Sendable {
    struct Dislike: Codable, Hashable, Sendable { var id: String; var name: String }

    var referral: String? = nil
    /// Creator code pasted on the first step (lemoraapp.com/r/CODE). Only saved once the server accepts it.
    var creatorCode: String? = nil
    var goal: String = "save_money"
    /// Every goal picked (multi-select); `goal` stays the first one. nil on older saves.
    var goals: [String]? = nil
    var household: Int = 2
    var current: Int = 182
    var target: Int = 168
    /// "Do you have a target weight?" nil = not answered yet (shown as yes). false skips the weight page.
    var hasTargetWeight: Bool? = nil
    var unit: String = "lb"
    var cuisines: [String] = ["all"]
    var diets: [String] = ["none"]
    var allergies: [String] = []
    var noAllergy: Bool = false
    var dislikes: [Dislike] = []
    /// Recipe types wanted (breakfast, lunch, dinner, snack, dessert). nil or empty = all of them.
    var meals: [String]? = nil
    var locMode: String? = nil
    var country: String = "US"
    var postal: String = ""
    var stores: [String] = []
    var budget: Int = 120
    var budgetTouched: Bool = false
    var noBudget: Bool = false
    var strategy: String = "balanced"
    var notif: String? = nil
    var plan: String = "annual"
    var completed: Bool = false
    /// True once the user has seen their personalized plan (all questions answered).
    var reachedPlan: Bool? = nil
    /// v3: kid-friendly meals, staples already at home, "build the cheapest week possible".
    var kidFriendly: Bool? = nil
    var pantry: [String]? = nil
    var cheapest: Bool? = nil
}

/// Savings estimate, same placeholder formula as the design (conservative_budget_v1).
nonisolated struct SavingsEstimate: Codable, Hashable, Sendable {
    var currency: String
    var baselineBudget: Int
    var baselineSource: String
    var rate: Double
    var weekly: Int
    var monthly: Int
    var annual: Int
    var method = "conservative_budget_v1"
    var availableDealData = false
    var confidence = "low"
}

@Observable
final class OnboardingModel {
    enum Screen: String, Codable, CaseIterable {
        case landing, signin, hear, goal, weightAsk, branch, people, diet, allergies, dislikes, meals, location, stores, budget, strategy, zip, kitchen, referral
        case thanks, notif, ready, generating, savings, reminder, plan, account, email, verify, paywall, done, finding, locked
    }

    enum AuthContext { case new, existing, merge }
    enum EmailMode { case create, signin }

    /// Allergies and disliked foods share one screen. Budget and shopping strategy share another.
    /// v3 order. `.finding` plays between the ZIP and the stores.
    /// The referral code is asked after "Your Lemora plan" (see next/back/skip).
    static let steps: [Screen] = [.zip, .stores, .budget, .goal, .kitchen, .people, .diet, .allergies, .dislikes]
    private static let storageKey = "lemora-onboarding-v2"
    private static let screenKey = "lemora-onboarding-v2-screen"

    // Persisted answers.
    var a: OnboardingAnswers { didSet { persist() } }
    var screen: Screen { didSet { UserDefaults.standard.set(screen.rawValue, forKey: Self.screenKey) } }

    // Session state.
    var authCtx: AuthContext = .new
    var emailMode: EmailMode = .create
    var reacted = false
    var bump = 0
    var nudgeUntil: Date = .distantPast
    var sadUntil: Date = .distantPast
    var dietNote = ""
    var aQuery = ""
    var iQuery = ""
    var moreOpen = false
    var email = ""
    var password = ""
    var code = ""
    var resetSent = false
    var busy = false
    var errorText: String? = nil
    var showMerge = false
    var doneMode = "new"
    var pct = 0
    var countProgress: Double = 0
    /// Nil until the flyer lookup finishes. Zero means the flyers did not lower any recipe.
    var flyerSavings: FlyerWeekSavings? = nil
    var flyerSavingsChecked = false
    var remoteAnswers: OnboardingAnswers? = nil
    var locating = false
    /// "Got a creator code?" field on the first step.
    var codeText = ""
    var codeCheck: CreatorCode.Check? = nil
    var codeChecking = false
    /// Creator filming mode. Typing "AD" as the referral code restarts the onboarding with "#ad" on the first screens.
    var adMode: Bool = UserDefaults.standard.bool(forKey: "lemora-creator-ad") {
        didSet { UserDefaults.standard.set(adMode, forKey: "lemora-creator-ad") }
    }
    /// This phone typed "AD" at least once (a creator). For life: the "Try for Free" lock never applies and every
    /// onboarding screen has a way back.
    /// "You're in the partner onboarding" animation after typing "AD".
    var partnerIntro = false
    var isCreator: Bool = UserDefaults.standard.bool(forKey: "lemora-creator") {
        didSet { UserDefaults.standard.set(isCreator, forKey: "lemora-creator") }
    }

    @ObservationIgnored var pendingSignUpStore: SignUp?
    /// True when the flow only shows the paywall (profile already complete).
    var paywallOnly = false
    @ObservationIgnored private var genTask: Task<Void, Never>?
    @ObservationIgnored let location = LocationService()

    /// How the app was opened. Reopening the app always lands on one of two pages:
    /// - all questions answered (even if they quit on the account page or the paywall) -> "Your Lemora plan";
    /// - otherwise -> the very first page ("Get started" / "Log in"), with fresh answers.
    /// - lapsed: finished before but no active subscription -> plan, then paywall.
    enum Entry { case signedOut, signedIn, lapsed }

    @ObservationIgnored private var needsRemoteAnswers = false

    /// Screens that only come after the last question.
    private static let afterQuestions: Set<Screen> = [.thanks, .notif, .ready, .generating, .savings, .reminder,
                                                      .plan, .account, .email, .verify, .paywall, .done, .locked]

    init(entry: Entry = .signedOut) {
        let saved = UserDefaults.standard.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(OnboardingAnswers.self, from: $0) }
        let lastScreen = UserDefaults.standard.string(forKey: Self.screenKey).flatMap { Screen(rawValue: $0) }
        let answeredAll = saved != nil && (saved?.reachedPlan == true || lastScreen.map { Self.afterQuestions.contains($0) } == true)
        // Reached the "Try for Free" screen once = it is the only way in until they pay.
        let creator = UserDefaults.standard.bool(forKey: "lemora-creator")
        let reachedGate = saved?.reachedPlan == true && !creator

        if entry == .lapsed {
            a = saved ?? OnboardingAnswers()
            paywallOnly = true
            screen = .locked
            needsRemoteAnswers = !answeredAll
        } else if reachedGate, let saved {
            a = saved
            // v3: once they reached "Try for Free", the app stays locked on that screen until they pay.
            screen = .locked
        } else if let saved, let last = lastScreen, Self.resumable.contains(last) || (creator && (last == .locked || last == .paywall)) {
            // Left in the middle of onboarding: back exactly where they were, with their answers.
            a = saved
            screen = last == .paywall ? .locked : last
        } else {
            // Fresh answers in memory; the old partial ones get overwritten as soon as they answer.
            a = OnboardingAnswers()
            screen = .landing
            // Signed in on a new phone: their answers may be saved online.
            needsRemoteAnswers = entry == .signedIn
        }
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: "LemoraOBScreen") { applyScreenshotPreset(raw) }
        #endif
        if screen == .savings { startCount() }
    }

    /// Screens a relaunch can reopen as they were. Sign-in, account and payment screens are not among them.
    private static let resumable: Set<Screen> = [.zip, .finding, .stores, .people, .kitchen, .budget, .goal, .diet,
                                                 .allergies, .dislikes, .referral, .thanks, .notif, .generating,
                                                 .savings, .plan]

    /// Answers not on this device: load them from Supabase and show the plan.
    func restoreRemoteAnswersIfNeeded() async {
        guard needsRemoteAnswers else { return }
        needsRemoteAnswers = false
        if let remote = await OnboardingSync.fetch(), remote.referral != nil || remote.reachedPlan == true {
            a = remote
            go(.plan)
        } else if paywallOnly {
            go(.locked)
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(a) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
    }

    static func clearSaved() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        UserDefaults.standard.removeObject(forKey: screenKey)
    }

    // MARK: Navigation

    /// Questions actually shown: the target-weight question only for body goals,
    /// and the weight page is skipped when they have no target weight.
    var flow: [Screen] {
        Self.steps.filter { s in
            if s == .weightAsk { return isBodyGoal }
            if s == .branch && isBodyGoal { return a.hasTargetWeight != false }
            return true
        }
    }

    var stepIndex: Int? { flow.firstIndex(of: screen) }

    func go(_ s: Screen) {
        genTask?.cancel()
        if s == .budget && !a.budgetTouched {
            a.budget = min(400, Int((Double(max(1, a.household)) * 65 / 5).rounded()) * 5)
        }
        withAnimation(.easeInOut(duration: 0.25)) {
            screen = s
        }
        reacted = false
        aQuery = ""
        iQuery = ""
        errorText = nil
        if s == .locked { a.reachedPlan = true }
        if s == .generating { startGen() }
        if s == .savings { startCount() }
    }

    func next() {
        // Referral code (after "Your Lemora plan") -> Thanks.
        if screen == .referral { adMode = false; go(.thanks); return }
        guard let i = stepIndex else { return }
        if !canContinue {
            let t = Date().addingTimeInterval(2)
            nudgeUntil = t
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(2050))
                if self.nudgeUntil == t { self.nudgeUntil = .distantPast }
            }
            return
        }
        if screen == .weightAsk && a.hasTargetWeight == nil { a.hasTargetWeight = true }
        if screen == .zip { go(.finding); return }
        let steps = flow
        go(i < steps.count - 1 ? steps[i + 1] : (a.reachedPlan == true && !isCreator ? .plan : .savings))
    }

    func back() {
        if screen == .referral { go(.plan); return }
        guard let i = stepIndex else { return }
        let steps = flow
        go(i > 0 ? steps[i - 1] : .landing)
    }

    /// Screens that need a real answer. Skip cannot pass them.
    var skipLocked: Bool {
        switch screen {
        case .zip, .stores: return !canContinue
        default: return false
        }
    }

    func skip() {
        guard !skipLocked else {
            let t = Date().addingTimeInterval(2)
            nudgeUntil = t
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(2050))
                if self.nudgeUntil == t { self.nudgeUntil = .distantPast }
            }
            return
        }
        if screen == .referral { adMode = false; go(.thanks); return }
        guard let i = stepIndex else { return }
        let steps = flow
        go(i < steps.count - 1 ? steps[i + 1] : (a.reachedPlan == true && !isCreator ? .plan : .savings))
    }

    /// Screens with no back button of their own: creators get one.
    static let creatorBackScreens: Set<Screen> = [.finding, .savings, .generating, .plan, .thanks, .notif, .locked]

    func creatorBack() {
        switch screen {
        case .finding: go(.zip)
        case .savings: go(flow.last ?? .dislikes)
        case .generating: go(.savings)
        case .plan: go(.generating)
        case .thanks: go(.referral)
        case .notif: go(.thanks)
        case .locked: go(.notif)
        default: back()
        }
    }

    func setHasTargetWeight(_ value: Bool) { a.hasTargetWeight = value; react() }

    var canContinue: Bool {
        switch screen {
        case .location, .zip: currentLocation != nil
        case .stores: !a.stores.isEmpty
        case .hear: a.referral != nil
        default: true
        }
    }

    /// Zesty reacts every time an answer changes on the current screen.
    func react() {
        reacted = true
        bump += 1
    }

    // MARK: Answers

    func setReferral(_ id: String) { a.referral = id; react() }

    /// "AD" is not a creator code: it is the creators' filming shortcut.
    static func isAdCode(_ raw: String) -> Bool { CreatorCode.normalize(raw) == "AD" }

    /// Creator typed "AD": back to the very first screen with fresh answers, "#ad" on, and the code field empty
    /// (it never stays filled in for the next take).
    func startCreatorTake() {
        // Close the code keyboard first: the screen under it is about to change.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        codeText = ""
        codeCheck = nil
        codeChecking = false
        nudgeUntil = .distantPast
        adMode = true
        isCreator = true
        withAnimation(.easeOut(duration: 0.25)) { partnerIntro = true }
        Task { @MainActor in
            // "You're in" covers the screen, the onboarding restarts underneath, then it fades away.
            try? await Task.sleep(for: .milliseconds(450))
            self.a = OnboardingAnswers()
            self.flyerSavings = nil
            self.flyerSavingsChecked = false
            self.authCtx = .new
            self.go(.landing)
            try? await Task.sleep(for: .milliseconds(1700))
            withAnimation(.easeInOut(duration: 0.35)) { self.partnerIntro = false }
        }
    }

    /// Checks the creator code, then saves it on the answers and on RevenueCat (`affiliate_code`).
    func applyCreatorCode(_ raw: String? = nil) async {
        if let raw { codeText = CreatorCode.normalize(raw) }
        if Self.isAdCode(codeText) { startCreatorTake(); return }
        let code = CreatorCode.normalize(codeText)
        codeText = code
        guard CreatorCode.isWellFormed(code) else { codeCheck = .unknown; return }
        codeChecking = true
        let result = await CreatorCode.apply(code)
        codeChecking = false
        codeCheck = result
        if result != .unknown { a.creatorCode = code }
        if result == .valid { react() }
    }
    /// Goals are multi-select; at least one always stays picked.
    func setGoal(_ id: String) {
        var picked = a.goals ?? [a.goal]
        if picked.contains(id) {
            if picked.count > 1 { picked.removeAll { $0 == id } }
        } else {
            picked.append(id)
        }
        a.goals = picked
        a.goal = picked.first ?? id
        react()
    }

    var selectedGoals: [String] { a.goals ?? [a.goal] }

    var goalLabels: String {
        AppFormat.list(selectedGoals.compactMap { id in OBCatalog.goals.first { $0.id == id }.map { lemoraLocalized($0.label) } })
    }
    func setHousehold(_ n: Int) { a.household = n; react() }

    func toggleCuisine(_ id: String) {
        var c = a.cuisines.filter { $0 != "all" }
        if c.contains(id) { c.removeAll { $0 == id } } else { c.append(id) }
        a.cuisines = c
        react()
    }

    func toggleAllCuisines() {
        a.cuisines = a.cuisines.contains("all") ? [] : ["all"]
        react()
    }

    func pickDiet(_ id: String) {
        if id == "none" {
            a.diets = ["none"]; dietNote = ""; react(); return
        }
        var d = a.diets.filter { $0 != "none" }
        if d.contains(id) {
            d.removeAll { $0 == id }
            a.diets = d.isEmpty ? ["none"] : d
            dietNote = ""
            react()
            return
        }
        var note = ""
        for c in OBCatalog.conflicts {
            let other: String? = id == c.a ? c.b : (id == c.b ? c.a : nil)
            if let other, d.contains(other) {
                d.removeAll { $0 == other }
                let kept = lemoraLocalized(OBCatalog.dietLabel[id] ?? id)
                note = String(localized: "\(lemoraLocalized(c.message)). Kept \(kept).")
            }
        }
        a.diets = d + [id]
        dietNote = note
        react()
    }

    func toggleNoAllergy() {
        a.noAllergy.toggle()
        a.allergies = []
        react()
    }

    func toggleAllergy(_ id: String) {
        if a.allergies.contains(id) { a.allergies.removeAll { $0 == id } } else { a.allergies.append(id) }
        a.noAllergy = false
        react()
    }

    func addAllergy(_ id: String) {
        if !a.allergies.contains(id) { a.allergies.append(id) }
        a.noAllergy = false
        aQuery = ""
        react()
    }

    func toggleDislike(id: String, name: String) {
        if a.dislikes.contains(where: { $0.id == id }) {
            a.dislikes.removeAll { $0.id == id }
        } else {
            a.dislikes.append(.init(id: id, name: name))
        }
        react()
    }

    func toggleMeal(_ id: String) {
        var picked = a.meals ?? []
        if picked.contains(id) { picked.removeAll { $0 == id } } else { picked.append(id) }
        a.meals = picked
        react()
    }

    func allMeals() {
        a.meals = []
        react()
    }

    var mealList: [String] {
        let picked = a.meals ?? []
        return picked.isEmpty ? [String(localized: "All meals")] : OBCatalog.meals.filter { picked.contains($0.id) }.map { lemoraLocalized($0.label) }
    }

    func addDislike(_ r: OBSearchResult) {
        if !a.dislikes.contains(where: { $0.id == r.id }) { a.dislikes.append(.init(id: r.id, name: r.en)) }
        iQuery = ""
        react()
    }

    func toggleStore(_ name: String) {
        let id = Self.storeId(name)
        if isStorePicked(name) { a.stores.removeAll { Self.storeId($0) == id } } else { a.stores.append(name) }
        react()
    }

    /// Stores are compared by id, so "IGA" picked in onboarding matches "iga" saved in the profile.
    func isStorePicked(_ name: String) -> Bool {
        let id = Self.storeId(name)
        return a.stores.contains { Self.storeId($0) == id }
    }

    // MARK: Nearby stores (from the flyers distributed at the user's postal code or ZIP)

    nonisolated struct NearbyStore: Decodable, Hashable, Sendable {
        let id: String
        let name: String
        let logo: String?
        let covered: Bool
    }

    var nearbyStores: [NearbyStore] = []
    var nearbyPostal = ""
    var nearbyLoading = false
    var nearbyLoadingCode = ""
    /// ZIP screen: Lemora's own code keyboard is open.
    var zipKeyboard = false

    /// Grocery stores at this postal code or ZIP, from the server (Quebec flyers, Instacart elsewhere,
    /// Woolworths and Coles in Australia). The previous area's stores are cleared before the lookup, so a
    /// failed or slow request can never leave another city's banners on screen.
    func loadNearbyStores() async {
        guard let loc = currentLocation else { nearbyStores = []; nearbyPostal = ""; return }
        let code = loc.postal.filter { !$0.isWhitespace }
        guard code != nearbyPostal else { return }
        // Already looking this code up (started on the ZIP screen): let that request finish.
        if nearbyLoading && nearbyLoadingCode == code { return }
        nearbyStores = []
        nearbyPostal = ""
        nearbyLoading = true
        nearbyLoadingCode = code
        defer { if nearbyLoadingCode == code { nearbyLoading = false } }
        guard let url = URL(string: "\(LemoraBackend.projectURL.absoluteString)/functions/v1/stores-near") else { return }
        struct Response: Decodable { let ok: Bool; let stores: [NearbyStore]? }
        // The first visit of an area is looked up live, which takes a few seconds: allow time, and retry once.
        for attempt in 0..<2 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
            // The user may have kept typing while the request was in flight.
            guard currentLocation?.postal.filter({ !$0.isWhitespace }) == code else { return }
            var request = URLRequest(url: url, timeoutInterval: 25)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(LemoraBackend.publishableKey, forHTTPHeaderField: "apikey")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["postal": code])
            guard let data = try? await URLSession.shared.data(for: request).0,
                  let decoded = try? JSONDecoder().decode(Response.self, from: data), decoded.ok,
                  let stores = decoded.stores, !stores.isEmpty else { continue }
            guard currentLocation?.postal.filter({ !$0.isWhitespace }) == code else { return }
            nearbyStores = stores
            nearbyPostal = code
            return
        }
    }

    func setBudget(_ v: Int) {
        a.budget = min(1000, max(30, v))
        a.noBudget = false
        a.budgetTouched = true
    }

    func toggleNoBudget() { a.noBudget.toggle(); react() }
    func setStrategy(_ id: String) { a.strategy = id; react() }

    // MARK: Location

    struct ResolvedLocation { let key: String; let name: String; let postal: String; let chains: [String] }

    var currentLocation: ResolvedLocation? {
        let pc = a.postal.uppercased().filter { !$0.isWhitespace }
        let ok: Bool
        if a.country == "CA" {
            ok = pc.count == 6 && pc.enumerated().allSatisfy { i, c in i % 2 == 0 ? c.isLetter && c.isASCII : c.isNumber }
        } else if a.country == "AU" {
            ok = pc.count == 4 && pc.allSatisfy(\.isNumber)
        } else {
            ok = pc.count == 5 && pc.allSatisfy(\.isNumber)
        }
        guard ok else { return nil }
        let region = OBData.regionOf(country: a.country, code: pc)
        let postal = a.country == "CA" ? String(pc.prefix(3)) + " " + String(pc.suffix(3)) : pc
        return ResolvedLocation(key: region.key, name: region.name, postal: postal,
                                chains: OBData.stores[a.country]?[region.key] ?? [])
    }

    /// Changes whenever the person picks or unpicks an option (not while typing or dragging a slider):
    /// drives the light selection haptic in onboarding and in the Profile editors.
    var hapticKey: Int {
        var h = Hasher()
        h.combine(a.referral); h.combine(a.goal); h.combine(a.goals); h.combine(a.household); h.combine(a.unit)
        h.combine(a.cuisines); h.combine(a.diets); h.combine(a.allergies); h.combine(a.noAllergy); h.combine(a.dislikes)
        h.combine(a.meals); h.combine(a.locMode); h.combine(a.country); h.combine(a.stores); h.combine(a.noBudget)
        h.combine(a.strategy); h.combine(a.notif); h.combine(a.plan)
        h.combine(a.kidFriendly); h.combine(a.pantry); h.combine(a.cheapest)
        return h.finalize()
    }

    /// "Falmouth, KY" for the code, so people can check they are placed at the right spot.
    var cityByPostal: [String: String] = [:]
    func placeName(_ loc: ResolvedLocation) -> String { cityByPostal[loc.postal] ?? loc.name }
    func lookupCity() async {
        guard let loc = currentLocation, cityByPostal[loc.postal] == nil else { return }
        let query = "\(loc.postal), \(a.country == "CA" ? "Canada" : a.country == "AU" ? "Australia" : "United States")"
        guard let mark = try? await CLGeocoder().geocodeAddressString(query).first else { return }
        let parts = [mark.locality ?? mark.subAdministrativeArea, mark.administrativeArea].compactMap { $0 }
        if !parts.isEmpty { cityByPostal[loc.postal] = parts.joined(separator: ", ") }
    }

    func allowLocation() {
        a.locMode = "auto"
        locating = true
        location.request()
    }

    /// Location already allowed (for example before an app update): find it again without asking.
    func locateIfAlreadyAllowed() {
        guard currentLocation == nil, !locating, location.isAuthorized else { return }
        a.locMode = "auto"
        locating = true
        location.requestIfAuthorized()
    }

    /// City instead of a postal code, for people who'd rather not share theirs.
    var cityQuery = ""
    var cityLooking = false
    var cityNotFound = false

    func findCity() async {
        let query = cityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2, !cityLooking else { return }
        cityLooking = true
        cityNotFound = false
        defer { cityLooking = false }
        guard let found = await LocationService.postalCode(forCity: query, country: a.country) else {
            cityNotFound = true
            return
        }
        applyDevicePostal(found.postal, usingDevice: false)
        a.locMode = "manual"
        if let loc = currentLocation, !found.place.isEmpty { cityByPostal[loc.postal] = found.place }
    }

    /// Called when the one-shot location lookup resolves.
    /// `usingDevice` keeps the detected place selected. A typed postal code or city passes false.
    func applyDevicePostal(_ code: String, usingDevice: Bool = true) {
        locating = false
        var cleaned = code.uppercased().filter { $0.isLetter || $0.isNumber }
        // Apple sometimes returns only the first half of a Canadian postal code ("H2T").
        // Flyer zones are chosen by that first half, so a neutral second half keeps it usable.
        if cleaned.count == 3, cleaned.first?.isLetter == true { cleaned += "0A0" }
        let country = cleaned.first?.isLetter == true ? "CA" : (cleaned.count == 4 ? "AU" : "US")
        if country != a.country { a.stores = [] }
        a.country = country
        a.postal = cleaned
        if usingDevice {
            a.locMode = "auto"
            let place = location.resolvedPlace
            if !place.isEmpty, let loc = currentLocation { cityByPostal[loc.postal] = place }
        }
        react()
    }

    func locationFailed() {
        locating = false
        a.locMode = "manual"
    }

    func setCountry(_ c: String) {
        guard c != a.country else { return }
        a.country = c; a.postal = ""; a.stores = []
        nearbyStores = []; nearbyPostal = ""
    }

    /// Typing a ZIP switches to the US, typing a postal code switches to Canada.
    func setPostal(_ v: String) {
        let cleaned = String(v.uppercased().filter { $0.isLetter || $0.isNumber || $0 == " " }.prefix(7))
        if let first = cleaned.first(where: { !$0.isWhitespace }) {
            // Letters = Canada. Digits keep Australia when it is picked, otherwise the US.
            let country = first.isNumber ? (a.country == "AU" ? "AU" : "US") : "CA"
            if country != a.country { a.country = country; a.stores = []; nearbyStores = []; nearbyPostal = "" }
        }
        a.locMode = "manual"
        a.postal = cleaned
    }

    // MARK: Derived

    var currency: String { a.country == "US" ? "USD" : a.country == "AU" ? "AUD" : "CAD" }

    var estimate: SavingsEstimate {
        let hh = max(1, a.household)
        let base = a.noBudget ? 60 * hh : a.budget
        let rates = ["one": 0.05, "balanced": 0.08, "max": 0.11]
        let rate = (rates[a.cheapest == true ? "max" : a.strategy] ?? 0.08) + Double(min(max(a.stores.count - 1, 0), 2)) * 0.01
        let w = Int((Double(base) * rate).rounded())
        return SavingsEstimate(currency: currency, baselineBudget: base,
                               baselineSource: a.noBudget ? "household_baseline" : "weekly_budget",
                               rate: rate, weekly: w, monthly: Int((Double(w) * 52 / 12).rounded()), annual: w * 52)
    }

    /// Whole amounts written the way the picked language writes them: "$1,000" or "1 000 $".
    static func money(_ n: Double) -> String {
        let number = Int(n.rounded()).formatted(.number.grouping(.automatic).locale(AppLanguage.current.locale))
        return AppLanguage.current == .fr ? "\(number) $" : "$\(number)"
    }

    var goalInfo: OBCatalog.Goal { OBCatalog.goals.first { $0.id == a.goal } ?? OBCatalog.goals[0] }
    var isBodyGoal: Bool { selectedGoals.contains { ["lose_weight", "build_muscle", "gain_weight", "maintain_weight"].contains($0) } }
    var strategyTitle: String {
        lemoraLocalized((OBCatalog.strategies.first { $0.id == a.strategy } ?? OBCatalog.strategies[1]).label).lowercased().capitalizedFirst
    }
    var dietList: [String] {
        a.diets.contains("none") ? [String(localized: "No Specific Diet")] : a.diets.map { lemoraLocalized(OBCatalog.dietLabel[$0] ?? $0) }
    }
    func allergenName(_ id: String) -> String {
        guard let item = OBData.allergens.first(where: { $0.id == id }) else { return id }
        return OBData.displayName(en: item.en, fr: item.fr)
    }

    // MARK: Generating + savings animations

    func startGen() {
        pct = 0
        genTask?.cancel()
        let start = Date()
        genTask = Task { @MainActor in
            while !Task.isCancelled {
                let k = min(1, Date().timeIntervalSince(start) / 6.0)
                let e = 1 - pow(1 - k, 1.6)
                let p = max(1, Int(e * 100))
                if p != self.pct { self.pct = p }
                if k >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func startCount() {
        countProgress = 0
        let start = Date()
        Task { @MainActor in
            while true {
                let k = min(1, Date().timeIntervalSince(start) / 1.3)
                self.countProgress = 1 - pow(1 - k, 3)
                if k >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    // MARK: Notifications

    func notifDeny() {
        Task { @MainActor in await self.askForNotifications() }
    }

    func notifAllow() {
        Task { @MainActor in await self.askForNotifications() }
    }

    /// Both buttons open Apple's own permission sheet. "Don't allow" no longer skips it.
    private func askForNotifications() async {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .denied,
           let url = URL(string: UIApplication.openSettingsURLString) {
            _ = await UIApplication.shared.open(url)
        }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        a.notif = granted ? "allowed" : "denied_system"
        // Last step before the blurred "Try for Free" screen.
        go(.locked)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
