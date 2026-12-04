import Foundation
import SwiftUI
import ClerkKit

/// Single source of app state. Views read from it and call intent methods; business rules live here
/// and in the engines, never in views.
@Observable
final class AppStore {
    private(set) var data: AppData
    private(set) var config = RemoteConfig()
    private(set) var deals: [Deal] = []
    private(set) var currentStorePrices: [StorePrice] = []
    private(set) var prices: [String: RecipePrice] = [:]
    private(set) var ranked: [ScoredRecipe] = []
    private(set) var liveDealsLoaded = false
    /// True while deals for a new area are being fetched (first visit of an area: ~40 s).
    private(set) var checkingNewArea = false
    /// When the current area load started (drives the ~1 min progress shown to the user).
    private(set) var checkingStartedAt = Date.now
    private var dealLoadID = 0
    private var lastDealsLoadAt: Date = .distantPast
    private(set) var dealLoadError: String?
    private(set) var currentPricesLoaded = false
    private(set) var currentPriceLoadError: String?

    let subscription = SubscriptionService()
    private(set) var recipes: [Recipe] = AppStore.launchRecipes()
    private var catalogueFromCache: Bool = FileManager.default.fileExists(atPath: SupabaseService.recipeCatalogueCacheURL.path)

    /// Cached catalogue (instant, no reshuffle at launch) plus the bundled original recipes.
    private static func launchRecipes() -> [Recipe] {
        let cached = SupabaseService.cachedRecipeCatalogue()
        guard !cached.isEmpty else { return RecipeCatalog.all }
        let ids = Set(cached.map(\.id))
        return cached + RecipeCatalog.all.filter { !ids.contains($0.id) }
    }
    private(set) var recipeCatalogueLoaded = false
    private(set) var recipeCatalogueError: String?

    private let repository: UserDataRepository
    private let analytics: AnalyticsTracking
    private let configProvider: RemoteConfigProvider
    private let engine = RecommendationEngine()
    private let pricing = PricingEngine()
    private let zesty = ZestyService()
    private var availableDeals: [Deal] = []
    private var availableStorePrices: [StorePrice] = []
    private var sessionPosition = 0
    /// In-flight Clerk + RevenueCat sign-out. A later login waits for it so it cannot sign the new user out.
    @ObservationIgnored private var sessionTeardown: Task<Void, Never>?

    init(repository: UserDataRepository = LocalUserDataRepository(),
         analytics: AnalyticsTracking = LogAnalytics(),
         configProvider: RemoteConfigProvider = BundledRemoteConfigProvider()) {
        self.repository = repository
        self.analytics = analytics
        self.configProvider = configProvider
        self.data = repository.load() ?? AppData()
        refreshDeals()
        NotificationCenter.default.addObserver(forName: .lemoraLanguageChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadForLanguage() }
        }
    }

    /// The language picked in the app changed: recipes, their reasons and labels are rebuilt in it.
    func reloadForLanguage() {
        let cached = SupabaseService.cachedRecipeCatalogue()
        if cached.isEmpty {
            recipes = recipes.filter { recipe in !RecipeCatalog.all.contains { $0.id == recipe.id } }
                + RecipeCatalog.all
            Task { await loadRecipeCatalogue(force: true) }
        } else {
            let ids = Set(cached.map(\.id))
            recipes = cached + RecipeCatalog.all.filter { !ids.contains($0.id) }
        }
        refreshRanking()
    }

    // MARK: Lifecycle

    func bootstrap() async {
        // One time, after the move to production sign-in (clerk.lemoraapp.com): accounts made with the
        // test sign-in no longer exist, so the device starts again from onboarding and a fresh sign-in.
        if !UserDefaults.standard.bool(forKey: "lemora.productionSignIn") {
            if data.account != nil {
                signOut()
                await awaitSessionTeardown()
            }
            UserDefaults.standard.set(true, forKey: "lemora.productionSignIn")
        }
        syncCurrency()
        config = await configProvider.fetch()
        // The launch screen no longer waits for the network. Every download starts now, side by side, and the
        // screens fill in as each one lands: RevenueCat (sign-in, then prices and the offer), the recipe
        // catalogue (already on the phone from the last launch), this week's deals and store prices.
        let userId = data.account?.userId
        Task {
            if let userId, !userId.isEmpty { await subscription.logIn(userId: userId) }
            await subscription.start()
        }
        Task { await loadRecipeCatalogue() }
        Task { await loadLiveDeals(); await loadCurrentPrices() }
        // Only a signed-in member needs an answer before the first screen (app or paywall). It comes from
        // RevenueCat's cache and Apple's receipt on the phone, and the launch screen waits for it 2 s at most.
        if data.onboardingComplete && isSignedIn {
            await waitAtMost(.seconds(2)) { await self.subscription.refreshEntitlements() }
        }
        analytics.track("app_opened", [:])
    }

    /// Returns when `work` finishes or after `limit`, whichever comes first. The work itself keeps going.
    private func waitAtMost(_ limit: Duration, _ work: @escaping @MainActor () async -> Void) async {
        let job = Task { await work() }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await job.value }
            group.addTask { try? await Task.sleep(for: limit) }
            _ = await group.next()
            group.cancelAll()
        }
    }

    func loadRecipeCatalogue(force: Bool = false) async {
        do {
            let result = try await SupabaseService.shared.fetchRecipeCatalogue()
            let fetched = result.recipes
            if !fetched.isEmpty && (force || result.changed || !catalogueFromCache) {
                let fetchedIds = Set(fetched.map(\.id))
                recipes = fetched + RecipeCatalog.all.filter { !fetchedIds.contains($0.id) }
                refreshRanking()
            }
            catalogueFromCache = true
            recipeCatalogueLoaded = true
            recipeCatalogueError = nil
        } catch {
            recipeCatalogueError = error.localizedDescription
            analytics.track("recipe_catalogue_load_failed", ["error": error.localizedDescription])
        }
    }

    private func persist() {
        repository.save(data)
    }

    func mutate(_ change: (inout AppData) -> Void) {
        change(&data)
        persist()
        syncCurrency()
    }

    /// Currency follows the location entered at onboarding unless the user picked one in Profile.
    func syncCurrency() {
        CurrencyState.shared.sync(countryCode: data.profile.location.countryCode, postalCode: data.profile.postalCode)
    }

    func setCurrency(_ currency: AppCurrency?) {
        CurrencyState.shared.override = currency
        syncCurrency()
        track("currency_changed", ["currency": currency?.rawValue ?? "auto"])
    }

    func track(_ event: String, _ props: [String: String] = [:]) {
        analytics.track(event, props)
    }

    // MARK: Account

    var isSignedIn: Bool { data.account != nil }

    func signIn(name: String, email: String) {
        mutate { $0.account = Account(name: name, email: email, createdAt: .now) }
        track("account_created")
    }

    func signOut() {
        Analytics.reset()
        mutate { $0.account = nil }
        OnboardingModel.clearSaved()
        startSessionTeardown()
    }

    func deleteAccount() {
        Analytics.reset()
        repository.wipe()
        data = AppData()
        availableDeals = []
        availableStorePrices = []
        refreshDeals()
        startSessionTeardown()
    }

    /// Clerk and RevenueCat sign-out. Stored so a later login can wait for it to finish.
    private func startSessionTeardown() {
        let previous = sessionTeardown
        sessionTeardown = Task { @MainActor in
            await previous?.value
            try? await Clerk.shared.auth.signOut()
            await self.subscription.logOut()
        }
    }

    /// Waits for an in-flight sign-out or account deletion before a new Clerk session starts.
    func awaitSessionTeardown() async {
        await sessionTeardown?.value
    }

    // MARK: Onboarding

    func completeOnboarding(with profile: UserProfile) {
        mutate {
            $0.profile = profile
            $0.onboardingComplete = true
        }
        Task {
            await loadLiveDeals()
            await loadCurrentPrices()
        }
        track("onboarding_completed", ["goal": profile.goal.rawValue])
    }

    func finishPaywall() {
        mutate {
            $0.paywallSeen = true
            if $0.welcomeSeen == nil { $0.welcomeSeen = false }
        }
    }

    var needsWelcome: Bool { data.welcomeSeen == false }

    func finishWelcome() {
        mutate { $0.welcomeSeen = true }
        track("welcome_completed")
    }

    /// Remembers the trial end date shown in the app. The purchase itself emits `trial_started`,
    /// and customer info schedules or cancels the reminder. No event is sent from here.
    func recordTrialStart(days: Int) {
        guard subscription.isInTrial else { return }
        mutate { $0.trialEndsAt = Calendar.current.date(byAdding: .day, value: days, to: .now) }
    }

    /// Personalized preview of the plan built from onboarding answers (before it is saved).
    func planPreview(for profile: UserProfile) -> PlanPreview {
        let now = Date.now
        let mine = Set(profile.storePreferences.filter { $0.value != .doNotRecommend }.map(\.key))
        var blocked = Set(profile.storePreferences.filter { $0.value == .doNotRecommend }.map(\.key))
        if !profile.shopsAtCostco { blocked.insert("costco") }
        let source = availableDeals
        let active = source.filter { $0.isActive(at: now) && !blocked.contains($0.retailerId) }
        let scoped = mine.isEmpty ? active : active.filter { mine.contains($0.retailerId) }
        let previewPrices = Dictionary(uniqueKeysWithValues: recipes.map {
            ($0.id, pricing.price(recipe: $0, servings: min(12, max(1, profile.householdSize)), deals: scoped))
        })
        let matches = engine.rank(recipes: recipes, profile: profile, taste: [:], seen: [],
                                  prices: previewPrices, weights: config.weights)
        let knownPrices = matches.compactMap(\.price.perServing)
        let perServing = knownPrices.isEmpty ? 0 : knownPrices.reduce(0, +) / Double(knownPrices.count)
        let topSavings = matches.map(\.price.savings).sorted(by: >).prefix(3).reduce(0, +)
        let names = mine.compactMap { RetailerCatalog.byId[$0]?.name }.sorted()
        return PlanPreview(matches: matches, excludedCount: recipes.count - matches.count, dealCount: scoped.count,
                           storeNames: names, averagePerServing: perServing, sampleWeeklySavings: topSavings)
    }

    /// This week's savings from real flyer deals for the stores picked in onboarding.
    /// The number is the sum of the four recipes that save the most. It is not a percent of the budget.
    func flyerWeekSavings(country: String, postal: String, storeNames: [String], household: Int) async -> FlyerWeekSavings? {
        let supported = SupportedCountry(rawValue: country) ?? .canada
        let location = UserLocation.manual(country: supported, postalCode: postal)
        guard let fetched = try? await SupabaseService.shared.fetchActiveDeals(location: location) else { return nil }
        let ids = Set(storeNames.map(OnboardingModel.storeId))
        let scoped = (ids.isEmpty ? fetched : fetched.filter { ids.contains($0.retailerId) }).filter { !$0.isSampleData && $0.isActive(at: .now) }
        guard !scoped.isEmpty else { return FlyerWeekSavings(weekly: 0, dealCount: 0, ends: nil) }
        let servings = min(12, max(1, household))
        let saved = recipes.map { pricing.price(recipe: $0, servings: servings, deals: scoped).savings }.sorted(by: >)
        let weekly = saved.prefix(4).reduce(0, +)
        return FlyerWeekSavings(weekly: weekly, dealCount: scoped.count, ends: scoped.map(\.validUntil).min())
    }

    func updateProfile(_ change: (inout UserProfile) -> Void) {
        let previousLocation = data.profile.location
        mutate { change(&$0.profile) }
        if data.profile.location != previousLocation {
            Task {
                await loadLiveDeals()
                await loadCurrentPrices()
            }
        } else {
            refreshDeals()
        }
    }

    func updateNotifications(_ prefs: NotificationPrefs) {
        mutate { $0.notifications = prefs }
    }

    // MARK: Entitlements

    /// Full app access is granted only by an active subscription (RevenueCat / StoreKit).
    /// Hard paywall: there is no bypass. TestFlight testers subscribe in Apple's sandbox, free.
    var isPremium: Bool { subscription.hasActiveSubscription }

    func has(_ entitlement: Entitlement) -> Bool { entitlement == .advancedAsk ? isPremium : true }

    func onSubscriptionChanged() {
        guard isPremium else { return }
        mutate { for i in $0.saved.indices { $0.saved[i].expiresAt = nil } }
    }

    // MARK: Deals & pricing

    /// Retailers the user accepts (preferred or acceptable). Empty means none chosen yet.
    var myStoreIds: Set<String> {
        Set(data.profile.storePreferences.filter { $0.value != .doNotRecommend }.map(\.key))
    }

    var blockedStoreIds: Set<String> {
        var blocked = Set(data.profile.storePreferences.filter { $0.value == .doNotRecommend }.map(\.key))
        if !data.profile.shopsAtCostco { blocked.insert("costco") }
        return blocked
    }

    /// Active, non-expired deals from stores the user hasn't excluded.
    func refreshDeals() {
        let now = Date.now
        currentStorePrices = availableStorePrices.filter {
            $0.staleAfter >= now
                && !blockedStoreIds.contains($0.retailerId)
                && isPriceCompatible($0, profile: data.profile)
        }
        let flyerDeals = availableDeals.filter {
            $0.isActive(at: now)
                && !blockedStoreIds.contains($0.retailerId)
                && isDealCompatible($0, profile: data.profile)
        }
        // Weekly promotions come only from this week's flyers: shelf-price discount flags can be weeks old.
        deals = flyerDeals
        refreshRanking()
    }

    /// Applies the user's food exclusions before deals power Steals, recipes,
    /// grocery lists, Discover, Ask, or meal pricing.
    private func isDealCompatible(_ deal: Deal, profile: UserProfile) -> Bool {
        if profile.dislikedIngredients.contains(where: { $0.id == deal.ingredientId }) { return false }
        if profile.allergyRefs.contains(where: { $0.kind == .ingredient && $0.id == deal.ingredientId }) { return false }

        for allergen in profile.allergies {
            let state = deal.allergenFlags[allergen.rawValue] ?? deal.allergenFlags[allergen.databaseId]
            if state == "contains" || state == "may_contain" || state == "mayContain" { return false }
        }

        let flags: [DietPreference: String] = [
            .vegetarian: "vegetarian", .vegan: "vegan", .pescatarian: "pescatarian",
            .keto: "keto", .lowCarb: "low_carb", .highProtein: "high_protein",
            .glutenFree: "gluten_free", .dairyFree: "dairy_free", .lactoseFree: "lactose_free",
            .halal: "halal", .kosher: "kosher",
        ]
        for diet in profile.diets where diet.isStrict {
            // A strict diet requires positive confirmation. "Unknown" is never treated as safe.
            if let key = flags[diet], deal.dietaryFlags[key] != "yes" { return false }
        }
        return true
    }

    private func isPriceCompatible(_ price: StorePrice, profile: UserProfile) -> Bool {
        if profile.dislikedIngredients.contains(where: { $0.id == price.ingredientId }) { return false }
        if profile.allergyRefs.contains(where: { $0.kind == .ingredient && $0.id == price.ingredientId }) { return false }
        for allergen in profile.allergies {
            let state = price.allergenFlags[allergen.rawValue] ?? price.allergenFlags[allergen.databaseId]
            if state == "contains" || state == "may_contain" || state == "mayContain" { return false }
        }
        let flags: [DietPreference: String] = [
            .vegetarian: "vegetarian", .vegan: "vegan", .pescatarian: "pescatarian",
            .keto: "keto", .lowCarb: "low_carb", .highProtein: "high_protein",
            .glutenFree: "gluten_free", .dairyFree: "dairy_free", .lactoseFree: "lactose_free",
            .halal: "halal", .kosher: "kosher",
        ]
        for diet in profile.diets where diet.isStrict {
            if let key = flags[diet], price.dietaryFlags[key] != "yes" { return false }
        }
        return true
    }

    /// Replaces development fixtures with the current, food-only weekly flyer feed.
    /// A valid location with no coverage intentionally returns no deals instead of showing another region.
    /// Loads this week's food deals for the user's area. A new US / Canada area is fetched once (~40 s):
    /// the app stays usable and the Deals tab shows a "checking deals near you" banner meanwhile.
    /// A newer load (location changed) always wins over an older one.
    func loadLiveDeals() async {
        dealLoadID += 1
        let loadID = dealLoadID
        checkingStartedAt = .now
        let slow = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, loadID == dealLoadID { checkingNewArea = true }
        }
        defer {
            slow.cancel()
            if loadID == dealLoadID { checkingNewArea = false }
        }
        do {
            var fetched = try await SupabaseService.shared.fetchActiveDeals(location: data.profile.location)
            // A new area can still be loading on the server: check again every 10 s for up to 2 minutes,
            // so deals appear by themselves without reopening the app.
            var tries = 0
            while fetched.isEmpty, data.profile.location.isSet, tries < 12, loadID == dealLoadID, !Task.isCancelled {
                tries += 1
                checkingNewArea = true
                try? await Task.sleep(for: .seconds(10))
                guard loadID == dealLoadID else { return }
                fetched = (try? await SupabaseService.shared.fetchActiveDeals(location: data.profile.location)) ?? []
            }
            guard loadID == dealLoadID else { return }
            availableDeals = fetched
            liveDealsLoaded = true
            lastDealsLoadAt = .now
            dealLoadError = nil
            refreshDeals()
        } catch {
            guard loadID == dealLoadID else { return }
            dealLoadError = error.localizedDescription
            // Never show sample prices to real users: keep the last live deals, or none.
            if !liveDealsLoaded {
                availableDeals = []
                refreshDeals()
            }
            analytics.track("live_deals_load_failed", ["error": error.localizedDescription])
        }
    }

    /// Weekly flyers change on different days (Tuesday, Thursday, two-week flyers...). Coming back to the app
    /// after an hour reloads deals and prices, so only this week's real offers are ever shown.
    func refreshDealsIfStale() async {
        guard Date.now.timeIntervalSince(lastDealsLoadAt) > 3600 else { refreshDeals(); return }
        await loadLiveDeals()
        await loadCurrentPrices()
    }

    func loadCurrentPrices() async {
        do {
            availableStorePrices = try await SupabaseService.shared.fetchCurrentPrices(location: data.profile.location)
            currentPricesLoaded = true
            currentPriceLoadError = nil
            refreshDeals()
        } catch {
            currentPriceLoadError = error.localizedDescription
            if !currentPricesLoaded { availableStorePrices = [] }
            refreshDeals()
            analytics.track("current_prices_load_failed", ["error": error.localizedDescription])
        }
    }

    func deals(myStoresOnly: Bool) -> [Deal] {
        guard myStoresOnly, !myStoreIds.isEmpty else { return deals }
        return deals.filter { myStoreIds.contains($0.retailerId) }
    }

    func storePrices(myStoresOnly: Bool) -> [StorePrice] {
        guard myStoresOnly, !myStoreIds.isEmpty else { return currentStorePrices }
        return currentStorePrices.filter { myStoreIds.contains($0.retailerId) }
    }

    /// Portions priced by default: the people in the household. Prices include fixed costs,
    /// so a meal for one costs more per portion than the recipe for four divided by four.
    func defaultServings(for recipe: Recipe) -> Int { min(12, max(1, data.profile.householdSize)) }

    func price(for recipe: Recipe, servings: Int? = nil) -> RecipePrice {
        let household = defaultServings(for: recipe)
        let wanted = servings ?? household
        if wanted == household, let cached = prices[recipe.id] { return cached }
        return pricing.price(recipe: recipe, servings: wanted,
                             deals: pricingDeals, currentPrices: pricingStorePrices)
    }

    private var pricingDeals: [Deal] {
        myStoreIds.isEmpty ? deals : deals.filter { myStoreIds.contains($0.retailerId) }
    }

    private var pricingStorePrices: [StorePrice] {
        myStoreIds.isEmpty ? currentStorePrices : currentStorePrices.filter { myStoreIds.contains($0.retailerId) }
    }

    private func refreshRanking() {
        let scoped = pricingDeals
        prices = Dictionary(uniqueKeysWithValues: recipes.map {
            ($0.id, pricing.price(recipe: $0, servings: defaultServings(for: $0), deals: scoped, currentPrices: pricingStorePrices))
        })
        let seen = Set(data.swipes.map(\.recipeId))
        ranked = engine.rank(recipes: recipes, profile: data.profile, taste: data.tasteWeights, seen: seen,
                             prices: prices, weights: config.weights)
    }

    func scored(_ recipe: Recipe) -> ScoredRecipe {
        if let hit = ranked.first(where: { $0.id == recipe.id }) { return hit }
        return engine.score(recipe, price: price(for: recipe), profile: data.profile, taste: data.tasteWeights,
                            seen: [], weights: config.weights)
    }

    func exclusionReason(for recipe: Recipe) -> String? {
        engine.exclusionReason(for: recipe, profile: data.profile)
    }

    func compatibility(of recipe: Recipe) -> [(DietPreference, TriState)] { engine.compatibility(of: recipe) }
    func allergens(of recipe: Recipe) -> (contains: [Allergen], mayContain: [Allergen]) { engine.allergens(of: recipe) }

    /// Recipes shown under Worth It This Week: deal-powered first, then the best value for the week,
    /// so the section always has recipes.
    var worthItRecipes: [ScoredRecipe] {
        let deal = worthIt
        let ids = Set(deal.map(\.id))
        func value(_ item: ScoredRecipe) -> Double {
            let weekly: Double = item.price.weeklyValueScore
            let fit: Double = item.score
            return weekly * 0.7 + fit * 0.3
        }
        let rest = ranked.filter { !ids.contains($0.id) }.sorted { value($0) > value($1) }
        return deal + rest
    }

    /// Worth It This Week: safe, personalized recipes that currently use deals.
    var worthIt: [ScoredRecipe] {
        ranked.filter { $0.price.dealCount > 0 }.sorted {
            let lhs = $0.price.weeklyValueScore * 0.85 + $0.score * 0.15
            let rhs = $1.price.weeklyValueScore * 0.85 + $1.score * 0.15
            return lhs > rhs
        }
    }

    func recipesUsing(ingredientId: String) -> [ScoredRecipe] {
        ranked.filter { recipe in
            recipe.recipe.ingredients.contains {
                PricingEngine.recipeIngredient($0.ingredientId, matches: ingredientId)
            }
        }
    }

    /// Steals: deals ordered by real value (discount with confidence). Deals without history rank last.
    func steals(myStoresOnly: Bool) -> [Deal] {
        deals(myStoresOnly: myStoresOnly).sorted { a, b in
            let fallbackA = max(a.dealScore, Double(a.discountPercent ?? 0)) * 0.50
                + a.commonFoodScore * 0.30 + a.healthPriorityScore * 0.20
            let fallbackB = max(b.dealScore, Double(b.discountPercent ?? 0)) * 0.50
                + b.commonFoodScore * 0.30 + b.healthPriorityScore * 0.20
            let av = (a.recommendationScore > 0 ? a.recommendationScore : fallbackA) * (a.confidence == .high ? 1.05 : 1)
            let bv = (b.recommendationScore > 0 ? b.recommendationScore : fallbackB) * (b.confidence == .high ? 1.05 : 1)
            return av > bv
        }
    }

    // MARK: Discover

    private var queueCutoff: Date { data.queueResetDate ?? .distantPast }

    var discoverQueue: [ScoredRecipe] {
        let swiped = Set(data.swipes.filter { $0.timestamp > queueCutoff }.map(\.recipeId))
        return ranked.filter { !swiped.contains($0.id) }
    }

    var calibrationDone: Int { data.swipes.filter(\.wasCalibration).count }
    var isCalibrating: Bool { calibrationDone < config.calibrationSwipes }

    var swipesToday: Int {
        data.swipes.filter { !$0.wasCalibration && Calendar.current.isDateInToday($0.timestamp) }.count
    }

    var swipesRemaining: Int? {
        if has(.unlimitedSwipes) || isCalibrating { return nil }
        return max(0, config.dailySwipeLimit - swipesToday)
    }

    var canSwipe: Bool { swipesRemaining.map { $0 > 0 } ?? true }

    func swipe(_ item: ScoredRecipe, _ direction: SwipeDirection) {
        guard canSwipe else { return }
        sessionPosition += 1
        let calibrating = isCalibrating
        let event = SwipeEvent(recipeId: item.id, direction: direction, timestamp: .now,
                               engineVersion: RecommendationEngine.version, positionInSession: sessionPosition,
                               reasonCodes: item.reasons.map(\.code.rawValue), wasCalibration: calibrating)
        let learned = engine.learn(from: item.recipe, direction: direction, weights: data.tasteWeights)
        mutate {
            $0.swipes.append(event)
            $0.tasteWeights = learned
        }
        if direction == .like {
            save(item.recipe)
        }
        refreshRanking()
        track(direction == .like ? "recipe_swiped_right" : "recipe_swiped_left", ["recipe": item.id])
        registerStreakSwipe()   // the streak day is 10 swipes (StreakGoal.swift)
    }

    func restartDiscovery() {
        mutate { $0.queueResetDate = .now }
    }

    // MARK: Saved

    var activeSaved: [SavedRecipe] {
        let now = Date.now
        return data.saved.filter { ($0.expiresAt ?? .distantFuture) > now }.sorted { $0.savedAt > $1.savedAt }
    }

    func isSaved(_ recipe: Recipe) -> Bool {
        activeSaved.contains { $0.recipeId == recipe.id }
    }

    func savedEntry(_ recipe: Recipe) -> SavedRecipe? {
        activeSaved.first { $0.recipeId == recipe.id }
    }

    func save(_ recipe: Recipe) {
        let expiry: Date? = has(.permanentSaves) ? nil : Date.now.addingTimeInterval(Double(config.temporarySaveHours) * 3600)
        mutate {
            $0.saved.removeAll { $0.recipeId == recipe.id }
            $0.saved.append(SavedRecipe(recipeId: recipe.id, savedAt: .now, expiresAt: expiry))
        }
        track("recipe_saved", ["recipe": recipe.id])
    }

    func unsave(_ recipe: Recipe) {
        mutate { $0.saved.removeAll { $0.recipeId == recipe.id } }
    }

    func addToMealPlan(recipeId: String, date: Date, slot: MealSlot) {
        let day = Calendar.current.startOfDay(for: date)
        mutate { d in
            var plan = d.mealPlan ?? []
            plan.removeAll { Calendar.current.isDate($0.date, inSameDayAs: day) && $0.mealType == slot }
            plan.append(MealPlanEntry(recipeId: recipeId, date: day, mealType: slot))
            d.mealPlan = plan
        }
    }

    func removeMealPlanEntry(_ id: UUID) {
        mutate { d in
            d.mealPlan?.removeAll { $0.id == id }
        }
    }

    func generateGrocery(from entries: [MealPlanEntry]) {
        for entry in entries {
            guard let recipe = recipes.first(where: { $0.id == entry.recipeId }) else { continue }
            addToGrocery(recipe, servings: defaultServings(for: recipe))
        }
    }

    // MARK: Grocery list

    func addToGrocery(_ recipe: Recipe, servings: Int) {
        let p = price(for: recipe, servings: servings)
        var addedDeal = false
        mutate { d in
            let stocked = d.pantry ?? []
            for line in p.lines {
                if PantryStock.covers(line.ingredientId, stocks: stocked) { continue }
                if let idx = d.grocery.firstIndex(where: { $0.ingredientId == line.ingredientId && $0.unit == line.unit && !$0.isChecked }) {
                    d.grocery[idx].quantity += line.quantity
                    if let cost = line.cost {
                        d.grocery[idx].estimatedCost = (d.grocery[idx].estimatedCost ?? 0) + cost
                    }
                    if !d.grocery[idx].recipeIds.contains(recipe.id) { d.grocery[idx].recipeIds.append(recipe.id) }
                } else {
                    d.grocery.append(GroceryItem(ingredientId: line.ingredientId, quantity: line.quantity, unit: line.unit,
                                                 recipeIds: [recipe.id], dealId: line.deal?.id,
                                                 retailerId: line.deal?.retailerId, estimatedCost: line.cost))
                }
                if line.deal != nil && line.savings > 0 { addedDeal = true }
            }
            if addedDeal { d.savingsActions.append(SavingsAction(date: .now, kind: .addedDealToList)) }
        }
        track("grocery_list_updated", ["recipe": recipe.id])
    }

    func addDealToGrocery(_ deal: Deal) {
        mutate { d in
            if PantryStock.covers(deal.ingredientId, stocks: d.pantry ?? []) { return }
            if !d.grocery.contains(where: { $0.dealId == deal.id && !$0.isChecked }) {
                d.grocery.append(GroceryItem(ingredientId: deal.ingredientId, quantity: Double(deal.multiBuyQuantity ?? 1),
                                             unit: .unit, recipeIds: [], dealId: deal.id, retailerId: deal.retailerId,
                                             estimatedCost: deal.salePrice))
            }
            d.savingsActions.append(SavingsAction(date: .now, kind: .addedDealToList))
        }
        track("deal_added_to_list", ["deal": deal.id])
    }

    func toggleGrocery(_ id: UUID) {
        mutate { d in
            if let i = d.grocery.firstIndex(where: { $0.id == id }) { d.grocery[i].isChecked.toggle() }
        }
        track("ingredient_checked")
    }

    func removeGrocery(_ id: UUID) {
        mutate { $0.grocery.removeAll { $0.id == id } }
    }

    func clearCheckedGrocery() {
        mutate { $0.grocery.removeAll(where: \.isChecked) }
    }

    var pantryItems: [PantryStock] { data.pantry ?? [] }

    /// Grocery lines the person still needs to buy. Pantry items stay saved, but they leave this list.
    var groceryToBuy: [GroceryItem] {
        data.grocery.filter { !PantryStock.covers($0.ingredientId, stocks: pantryItems) }
    }

    func addToPantry(ingredientId: String) {
        mutate { d in
            var items = d.pantry ?? []
            guard !PantryStock.covers(ingredientId, stocks: items) else { return }
            items.append(PantryStock(ingredientId: ingredientId, name: IngredientCatalog.name(ingredientId)))
            d.pantry = items
        }
    }

    /// Adds the catalogue ingredient named exactly like this. Returns false when it is not in the catalogue:
    /// the pantry only holds real ingredients, so recipes and the grocery list can recognize them.
    @discardableResult
    func addToPantry(named query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = PantryStock.exactIngredientId(trimmed) else { return false }
        addToPantry(ingredientId: id)
        return true
    }

    func removeFromPantry(ingredientId: String) {
        mutate { d in
            d.pantry?.removeAll { stock in
                stock.ingredientId == ingredientId || (stock.ingredientId == nil && PantryStock.covers(ingredientId, stocks: [stock]))
            }
        }
    }

    func removeFromPantry(id: UUID) {
        mutate { d in
            d.pantry?.removeAll { $0.id == id }
        }
    }

    func dealById(_ id: String?) -> Deal? {
        guard let id else { return nil }
        return deals.first { $0.id == id }
    }

    // MARK: Cooking & savings

    @discardableResult
    func cook(_ recipe: Recipe) -> CookLog {
        let p = price(for: recipe)
        let log = CookLog(recipeId: recipe.id, date: .now, madeWithDeal: p.dealCount > 0, savings: estimatedSavings(for: recipe))
        mutate { $0.cookLogs.append(log) }
        track("recipe_cooked", ["recipe": recipe.id])
        return log
    }

    func setMadeWithDeal(_ logId: UUID, _ value: Bool) {
        mutate { d in
            if let i = d.cookLogs.firstIndex(where: { $0.id == logId }) {
                let old = d.cookLogs[i]
                d.cookLogs[i] = CookLog(id: old.id, recipeId: old.recipeId, date: old.date, madeWithDeal: value, savings: old.savings, planEntryId: old.planEntryId)
            }
        }
    }

    func cookLog(_ id: UUID) -> CookLog? { data.cookLogs.first { $0.id == id } }

    /// Money saved by cooking this recipe with Lemora.
    /// - This week's deals when the recipe has some.
    /// - Otherwise an average, since we don't know where the groceries were bought: the gap between an
    ///   average store and the cheapest one, or the usual saving of shopping a planned list on sale.
    func estimatedSavings(for recipe: Recipe) -> Double {
        let p = price(for: recipe)
        if p.savings > 0.009 { return p.savings }
        let servings = Double(max(p.servings, 1))
        let storePrices = recipe.storePricesPerServing.values.filter { $0 > 0 }
        var spread = 0.0
        if storePrices.count >= 2, let low = storePrices.min() {
            let average = storePrices.reduce(0, +) / Double(storePrices.count)
            spread = (average - low) * servings
        }
        let discounts = deals.compactMap(\.discountPercent).filter { $0 > 0 && $0 < 80 }
        let averageDiscount: Double = discounts.isEmpty ? 25 : Double(discounts.reduce(0, +)) / Double(discounts.count)
        let rate = min(0.30, max(0.12, averageDiscount / 100 * 0.6))
        let fallbackCost: Double = storePrices.max().map { $0 * servings } ?? 3.5 * servings
        let baseline: Double = p.regularTotal ?? p.total ?? fallbackCost
        let typical = baseline * rate
        return (max(spread, typical) * 100).rounded() / 100
    }

    /// Meals in the week plan count as cooked once their day is over. Each one is logged once,
    /// with the savings it had then, so the total in Profile stays true and stable.
    /// Older cooked meals saved with no amount get their average saving too.
    func logPastPlannedMeals() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let logged = Set(data.cookLogs.compactMap(\.planEntryId))
        let due = (data.mealPlan ?? []).filter { cal.startOfDay(for: $0.date) < today && !logged.contains($0.id) }
        var newLogs: [CookLog] = []
        for entry in due {
            guard let recipe = recipes.first(where: { $0.id == entry.recipeId }) else {
                newLogs.append(CookLog(recipeId: entry.recipeId, date: entry.date, madeWithDeal: false, savings: 0, planEntryId: entry.id))
                continue
            }
            let p = price(for: recipe)
            let counts = !cookedByHand(entry.recipeId, on: entry.date)
            newLogs.append(CookLog(recipeId: recipe.id, date: entry.date, madeWithDeal: counts && p.dealCount > 0,
                                   savings: counts ? estimatedSavings(for: recipe) : 0, planEntryId: entry.id))
        }
        // Meals counted before with 0 $ (no deal that week): give them their average saving.
        var fixed: [UUID: Double] = [:]
        for log in data.cookLogs where log.savings < 0.009 {
            guard let recipe = recipes.first(where: { $0.id == log.recipeId }) else { continue }
            if log.planEntryId != nil && cookedByHand(log.recipeId, on: log.date) { continue }
            let amount = estimatedSavings(for: recipe)
            if amount > 0.009 { fixed[log.id] = amount }
        }
        guard !newLogs.isEmpty || !fixed.isEmpty else { return }
        mutate { d in
            for i in d.cookLogs.indices {
                let old = d.cookLogs[i]
                if let amount = fixed[old.id] {
                    d.cookLogs[i] = CookLog(id: old.id, recipeId: old.recipeId, date: old.date, madeWithDeal: old.madeWithDeal,
                                            savings: amount, planEntryId: old.planEntryId)
                }
            }
            d.cookLogs.append(contentsOf: newLogs)
        }
    }

    /// Already checked off by hand that day: a planned meal then isn't counted twice.
    private func cookedByHand(_ recipeId: String, on date: Date) -> Bool {
        data.cookLogs.contains {
            $0.planEntryId == nil && $0.recipeId == recipeId && Calendar.current.isDate($0.date, inSameDayAs: date)
        }
    }

    /// Meals counted as cooked: checked off by hand, or planned and past.
    var mealsCookedCount: Int {
        data.cookLogs.filter { $0.planEntryId == nil || $0.savings > 0.009 }.count
    }

    func timesCooked(_ recipe: Recipe) -> Int { data.cookLogs.filter { $0.recipeId == recipe.id }.count }

    /// Every cooked meal counts, with its deal saving or its average saving.
    var totalSaved: Double { data.cookLogs.reduce(0) { $0 + $1.savings } }

    var savedThisMonth: Double {
        let cal = Calendar.current
        return data.cookLogs.filter { cal.isDate($0.date, equalTo: .now, toGranularity: .month) }
            .reduce(0) { $0 + $1.savings }
    }

    // MARK: Streaks

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func dayKey(_ date: Date) -> String { Self.dayFormatter.string(from: date) }

    func markActive() {
        guard isSignedIn else { return }
        let key = dayKey(.now)
        guard !data.activeDays.contains(key) else { return }
        mutate { $0.activeDays.append(key) }
    }

    /// Wise Streak: consecutive days with app activity, ending today (or yesterday).
    var wiseStreakDays: Int {
        let days = Set(data.activeDays)
        let cal = Calendar.current
        var cursor = Date.now
        if !days.contains(dayKey(cursor)) { cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor }
        var count = 0
        while days.contains(dayKey(cursor)) {
            count += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return count
    }

    /// Activity for Mon–Sun of the current week.
    var wiseWeek: [(label: String, active: Bool, isToday: Bool)] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let start = cal.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let days = Set(data.activeDays)
        // Mon–Sun initials in the app language (L M M J V S D in French).
        var symbolCalendar = Calendar(identifier: .gregorian)
        symbolCalendar.locale = AppLanguage.current.locale
        let narrow = symbolCalendar.veryShortStandaloneWeekdaySymbols
        let symbols = narrow.count == 7 ? Array(narrow[1...6]) + [narrow[0]] : ["M", "T", "W", "T", "F", "S", "S"]
        // Only the days of the current streak are checked: once a streak breaks, older days are cleared.
        let streak = wiseStreakDays
        let anchor = days.contains(dayKey(.now)) ? Date.now : (cal.date(byAdding: .day, value: -1, to: .now) ?? .now)
        let streakStart = cal.startOfDay(for: cal.date(byAdding: .day, value: -(max(streak, 1) - 1), to: anchor) ?? anchor)
        return (0..<7).map { i in
            let date = cal.date(byAdding: .day, value: i, to: start) ?? start
            let inStreak = streak > 0 && cal.startOfDay(for: date) >= streakStart
            return (symbols[i], inStreak && days.contains(dayKey(date)), cal.isDateInToday(date))
        }
    }

    private func savingsWeekKeys() -> Set<String> {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let dates = data.cookLogs.filter(\.madeWithDeal).map(\.date) + data.savingsActions.map(\.date)
        return Set(dates.map { weekKey($0, cal) })
    }

    private func weekKey(_ date: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return "\(c.yearForWeekOfYear ?? 0)-\(c.weekOfYear ?? 0)"
    }

    var savingsThisWeekDone: Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        return savingsWeekKeys().contains(weekKey(.now, cal))
    }

    /// Savings Streak: consecutive weeks with at least one deal-linked action.
    var savingsStreakWeeks: Int {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let weeks = savingsWeekKeys()
        var cursor = Date.now
        if !weeks.contains(weekKey(cursor, cal)) { cursor = cal.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor }
        var count = 0
        while weeks.contains(weekKey(cursor, cal)) {
            count += 1
            guard let prev = cal.date(byAdding: .weekOfYear, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return count
    }

    // MARK: Ask

    func zestyAllowance() async throws -> ZestyAllowance {
        try await zesty.allowance()
    }

    func ask(_ query: String, conversationId: String?) async throws -> ZestyAskResponse {
        let response = try await zesty.ask(
            message: query,
            conversationId: conversationId,
            data: data,
            recipes: recipes,
            acceptedStoreIds: myStoreIds,
            blockedStoreIds: blockedStoreIds
        )
        track("ask_query_sent", ["model": response.model])
        return response
    }
}

/// A short UI text in the in-app language (for texts not yet in Localizable.xcstrings).
func lemoraText(_ en: String, fr: String, es: String) -> String {
    switch LanguageState.shared.current {
    case .fr: fr
    case .es: es
    case .en: en
    }
}
