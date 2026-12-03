import Foundation

nonisolated enum TriState: String, Codable, Sendable {
    case yes, no, uncertain
}

/// UserGoal: the user's main objective. Reused by ranking, the savings reminder and the plan.
nonisolated enum Goal: String, Codable, CaseIterable, Identifiable, Sendable {
    case saveMoney, eatHealthier, loseWeight, buildMuscle, gainWeight, maintain, discover, mealPrep, other

    static let onboardingCases: [Goal] = [.saveMoney, .eatHealthier, .loseWeight, .buildMuscle, .gainWeight, .maintain, .discover, .mealPrep]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .saveMoney: lemoraLocalized("Save Money on Groceries")
        case .eatHealthier: lemoraLocalized("Eat Healthier")
        case .loseWeight: lemoraLocalized("Lose Weight")
        case .buildMuscle: lemoraLocalized("Build Muscle")
        case .gainWeight: lemoraLocalized("Gain Weight")
        case .maintain: lemoraLocalized("Maintain Weight")
        case .discover: lemoraLocalized("Discover Better Meals")
        case .mealPrep: lemoraLocalized("Meal Prep")
        case .other: lemoraLocalized("Something Else")
        }
    }

    var subtitle: String {
        switch self {
        case .saveMoney: lemoraLocalized("Spend less every week")
        case .eatHealthier: lemoraLocalized("More balanced, whole meals")
        case .loseWeight: lemoraLocalized("Lighter meals that still fill you up")
        case .buildMuscle: lemoraLocalized("Protein-packed meals")
        case .gainWeight: lemoraLocalized("Hearty, satisfying meals")
        case .maintain: lemoraLocalized("Keep things steady")
        case .discover: lemoraLocalized("New favorites every week")
        case .mealPrep: lemoraLocalized("Cook once, eat all week")
        case .other: lemoraLocalized("A bit of everything")
        }
    }

    var symbol: String {
        switch self {
        case .saveMoney: "dollarsign.circle.fill"
        case .eatHealthier: "leaf.fill"
        case .loseWeight: "figure.walk"
        case .buildMuscle: "dumbbell.fill"
        case .gainWeight: "arrow.up.right.circle.fill"
        case .maintain: "equal.circle.fill"
        case .discover: "sparkles"
        case .mealPrep: "takeoutbag.and.cup.and.straw.fill"
        case .other: "ellipsis.circle.fill"
        }
    }

    var needsBodyMetrics: Bool {
        self == .loseWeight || self == .buildMuscle || self == .gainWeight
    }

    /// Zesty's reaction when this goal is picked.
    var reaction: String {
        switch self {
        case .saveMoney: lemoraLocalized("Love it. Every plan will put savings first.")
        case .eatHealthier: lemoraLocalized("Fresh, balanced meals it is.")
        case .loseWeight: lemoraLocalized("I'll find lighter meals that still fill you up.")
        case .buildMuscle: lemoraLocalized("Protein-packed meals coming right up.")
        case .gainWeight: lemoraLocalized("Hearty, satisfying meals. I'm on it.")
        case .maintain: lemoraLocalized("Balanced meals to keep you steady.")
        case .discover: lemoraLocalized("Ooh, I love trying new things too!")
        case .mealPrep: lemoraLocalized("Batch-friendly meals that save you time.")
        case .other: lemoraLocalized("Got it!")
        }
    }

    /// Shown under the savings estimate: Lemora always helps save, plus the personal goal.
    var savingsReminder: String {
        switch self {
        case .saveMoney: lemoraLocalized("Saving money is your main goal, so every plan puts the best deals first.")
        case .eatHealthier: lemoraLocalized("Spend smarter while finding meals that fit the way you want to eat.")
        case .loseWeight: lemoraLocalized("Save on groceries while discovering meals aligned with your goal.")
        case .buildMuscle: lemoraLocalized("Save money while staying focused on building muscle.")
        case .gainWeight: lemoraLocalized("Save on groceries while eating hearty meals that support your goal.")
        case .maintain: lemoraLocalized("Save on groceries while keeping your meals balanced and steady.")
        case .discover: lemoraLocalized("Save on groceries while discovering meals you'll actually love.")
        case .mealPrep: lemoraLocalized("Save money and time with batch-friendly meals built around deals.")
        case .other: lemoraLocalized("Save on groceries with meals picked just for you.")
        }
    }
}

/// UserDietPreferences are a set of these. Strict diets are hard filters; soft ones shape ranking.
nonisolated enum DietPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case everything, plantBased, wholeFood, mediterranean, flexitarian, pescatarian, vegetarian, vegan
    case lowCarb, keto, highProtein, glutenFree, lactoseFree, dairyFree, halal, kosher

    var id: String { rawValue }

    var title: String {
        switch self {
        case .everything: lemoraLocalized("No Specific Diet")
        case .plantBased: lemoraLocalized("Plant-Based")
        case .wholeFood: lemoraLocalized("Whole-Food Focused")
        case .mediterranean: lemoraLocalized("Mediterranean")
        case .flexitarian: lemoraLocalized("Flexitarian")
        case .pescatarian: lemoraLocalized("Pescatarian")
        case .vegetarian: lemoraLocalized("Vegetarian")
        case .vegan: lemoraLocalized("Vegan")
        case .lowCarb: lemoraLocalized("Low Carb")
        case .keto: lemoraLocalized("Keto")
        case .highProtein: lemoraLocalized("High Protein")
        case .glutenFree: lemoraLocalized("Gluten-Free")
        case .lactoseFree: lemoraLocalized("Lactose-Free")
        case .dairyFree: lemoraLocalized("Dairy-Free")
        case .halal: lemoraLocalized("Halal")
        case .kosher: lemoraLocalized("Kosher")
        }
    }

    var subtitle: String {
        switch self {
        case .everything: lemoraLocalized("Everything's on the menu")
        case .plantBased: lemoraLocalized("Only foods from plants")
        case .wholeFood: lemoraLocalized("Minimally processed")
        case .mediterranean: lemoraLocalized("Veggies, fish, olive oil")
        case .flexitarian: lemoraLocalized("Mostly plants, some meat")
        case .pescatarian: lemoraLocalized("Fish, no meat")
        case .vegetarian: lemoraLocalized("No meat or fish")
        case .vegan: lemoraLocalized("No animal products")
        case .lowCarb: lemoraLocalized("Fewer carbs")
        case .keto: lemoraLocalized("Very low carb")
        case .highProtein: lemoraLocalized("Protein first")
        case .glutenFree: lemoraLocalized("No gluten")
        case .lactoseFree: lemoraLocalized("No lactose")
        case .dairyFree: lemoraLocalized("No dairy at all")
        case .halal: lemoraLocalized("No pork")
        case .kosher: lemoraLocalized("No pork or shellfish")
        }
    }

    var symbol: String {
        switch self {
        case .everything: "fork.knife"
        case .plantBased: "leaf.fill"
        case .wholeFood: "carrot.fill"
        case .mediterranean: "sun.max.fill"
        case .flexitarian: "arrow.triangle.2.circlepath"
        case .pescatarian: "fish.fill"
        case .vegetarian: "leaf"
        case .vegan: "leaf.circle.fill"
        case .lowCarb: "chart.line.downtrend.xyaxis"
        case .keto: "flame.fill"
        case .highProtein: "dumbbell.fill"
        case .glutenFree: "circle.slash"
        case .lactoseFree: "drop.fill"
        case .dairyFree: "cup.and.saucer.fill"
        case .halal: "moon.stars.fill"
        case .kosher: "checkmark.seal.fill"
        }
    }

    /// Strict diets are hard filters. Soft ones only influence ranking.
    var isStrict: Bool {
        switch self {
        case .everything, .wholeFood, .mediterranean, .flexitarian, .lowCarb, .highProtein: false
        default: true
        }
    }
}

/// Real compatibility rules so a diet profile can never contradict itself.
nonisolated enum DietRules {
    struct Resolution: Sendable {
        let diets: Set<DietPreference>
        /// Short explanation when Lemora resolved a conflict for the user.
        let note: String?
    }

    /// Eating patterns about animal products. Only one can apply at a time.
    static let patterns: Set<DietPreference> = [.vegan, .plantBased, .vegetarian, .pescatarian, .flexitarian]

    /// True when every meal that satisfies `a` automatically satisfies `b`.
    static func implies(_ a: DietPreference, _ b: DietPreference) -> Bool {
        switch (a, b) {
        case (.vegan, .lactoseFree), (.vegan, .dairyFree), (.plantBased, .lactoseFree), (.plantBased, .dairyFree),
             (.dairyFree, .lactoseFree), (.keto, .lowCarb):
            true
        default:
            false
        }
    }

    static func conflicts(_ a: DietPreference, _ b: DietPreference) -> Bool {
        a != b && patterns.contains(a) && patterns.contains(b)
    }

    static func toggle(_ diet: DietPreference, in current: Set<DietPreference>) -> Resolution {
        if diet == .everything {
            return Resolution(diets: current == [.everything] ? [] : [.everything], note: nil)
        }
        var set = current
        set.remove(.everything)
        if set.contains(diet) {
            set.remove(diet)
            return Resolution(diets: set, note: nil)
        }
        if let parent = set.first(where: { implies($0, diet) }) {
            return Resolution(diets: set, note: lemoraL("%@ meals are already %@, so you're covered.", "\(parent.title)", "\(diet.title.lowercased())"))
        }
        let redundant = set.filter { implies(diet, $0) }
        let replaced = set.filter { conflicts(diet, $0) }
        set.subtract(redundant)
        set.subtract(replaced)
        set.insert(diet)
        var note: String? = nil
        if let old = replaced.first {
            note = lemoraL("%@ replaces %@. You can follow one eating style at a time.", "\(diet.title)", "\(old.title)")
        } else if let old = redundant.first {
            note = lemoraL("%@ already covers %@.", "\(diet.title)", "\(old.title.lowercased())")
        }
        return Resolution(diets: set, note: note)
    }

    /// A valid profile has no conflicting patterns, no redundant pairs and an exclusive "No Specific Diet".
    static func isValid(_ diets: Set<DietPreference>) -> Bool {
        if diets.contains(.everything) && diets.count > 1 { return false }
        if diets.filter({ patterns.contains($0) }).count > 1 { return false }
        for a in diets { for b in diets where implies(a, b) { return false } }
        return true
    }
}

/// Core allergen flags carried by recipe ingredients (`contains` / `mayContain`).
/// User allergies reference the larger allergen database, which maps onto these.
nonisolated enum Allergen: String, Codable, CaseIterable, Identifiable, Sendable {
    case peanuts, treeNuts, milk, egg, fish, shellfish, soy, wheat, sesame

    var id: String { rawValue }

    var title: String {
        switch self {
        case .peanuts: lemoraLocalized("Peanuts")
        case .treeNuts: lemoraLocalized("Tree nuts")
        case .milk: lemoraLocalized("Milk")
        case .egg: lemoraLocalized("Egg")
        case .fish: lemoraLocalized("Fish")
        case .shellfish: lemoraLocalized("Shellfish")
        case .soy: lemoraLocalized("Soy")
        case .wheat: lemoraLocalized("Wheat")
        case .sesame: lemoraLocalized("Sesame")
        }
    }

    /// Allergen-database id for legacy values.
    var databaseId: String {
        switch self {
        case .peanuts: "peanut"
        case .treeNuts: "tree_nuts"
        default: rawValue
        }
    }
}

nonisolated enum Cuisine: String, Codable, CaseIterable, Identifiable, Sendable {
    case italian, mexican, japanese, korean, indian, greek, middleEastern
    case american, french, thai, vietnamese, caribbean, mediterranean

    var id: String { rawValue }

    var title: String {
        switch self {
        case .italian: lemoraLocalized("Italian")
        case .mexican: lemoraLocalized("Mexican")
        case .japanese: lemoraLocalized("Japanese")
        case .korean: lemoraLocalized("Korean")
        case .indian: lemoraLocalized("Indian")
        case .greek: lemoraLocalized("Greek")
        case .middleEastern: lemoraLocalized("Middle Eastern")
        case .american: lemoraLocalized("American")
        case .french: lemoraLocalized("French")
        case .thai: lemoraLocalized("Thai")
        case .vietnamese: lemoraLocalized("Vietnamese")
        case .caribbean: lemoraLocalized("Caribbean")
        case .mediterranean: lemoraLocalized("Mediterranean")
        }
    }
}

nonisolated enum MealType: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast, lunch, dinner, snack, dessert

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: lemoraLocalized("Breakfast")
        case .lunch: lemoraLocalized("Lunch")
        case .dinner: lemoraLocalized("Dinner")
        case .snack: lemoraLocalized("Snacks")
        case .dessert: lemoraLocalized("Desserts")
        }
    }

    var emoji: String {
        switch self {
        case .breakfast: "🥞"
        case .lunch: "🥪"
        case .dinner: "🍝"
        case .snack: "🍿"
        case .dessert: "🍰"
        }
    }
}

/// UserShoppingStrategy. Raw values are stable storage keys.
nonisolated enum ShoppingStrategy: String, Codable, CaseIterable, Identifiable, Sendable {
    case convenience, balanced, maximumSavings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .convenience: lemoraLocalized("One Store")
        case .balanced: lemoraLocalized("Balanced")
        case .maximumSavings: lemoraLocalized("Max Savings")
        }
    }

    var subtitle: String {
        switch self {
        case .convenience: lemoraLocalized("Keep it simple. Prefer one grocery store.")
        case .balanced: lemoraLocalized("Use another store when the savings are worth it.")
        case .maximumSavings: lemoraLocalized("Find the best deals across multiple stores.")
        }
    }

    var symbol: String {
        switch self {
        case .convenience: "bag.fill"
        case .balanced: "scalemass.fill"
        case .maximumSavings: "chart.line.uptrend.xyaxis"
        }
    }

    var reaction: String {
        switch self {
        case .convenience: lemoraLocalized("Simple and quick. One store it is.")
        case .balanced: lemoraLocalized("Smart. I'll only suggest a second store when it's worth it.")
        case .maximumSavings: lemoraLocalized("Deal hunter! I'll dig through every store you picked.")
        }
    }
}

nonisolated enum StorePreference: String, Codable, Sendable {
    case preferred, acceptable, doNotRecommend

    var title: String {
        switch self {
        case .preferred: lemoraLocalized("Preferred")
        case .acceptable: lemoraLocalized("Acceptable")
        case .doNotRecommend: lemoraLocalized("Don't recommend")
        }
    }
}

/// ReferralSource: "How did you hear about us?" Stored on the profile and sent to analytics.
nonisolated enum ReferralSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case tiktok, instagram, youtube, facebook, google, appStore, friends, other, x, tv

    static let onboardingCases: [ReferralSource] = [.tiktok, .instagram, .youtube, .facebook, .google, .appStore, .friends, .other]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tiktok: "TikTok"
        case .instagram: "Instagram"
        case .youtube: "YouTube"
        case .facebook: "Facebook"
        case .google: "Google"
        case .appStore: "App Store"
        case .friends: lemoraLocalized("Friends or Family")
        case .other: lemoraLocalized("Other")
        case .x: "X"
        case .tv: lemoraLocalized("TV")
        }
    }

    var symbol: String {
        switch self {
        case .tiktok: "music.note"
        case .instagram: "camera.fill"
        case .youtube: "play.rectangle.fill"
        case .facebook: "f.circle.fill"
        case .google: "magnifyingglass"
        case .appStore: "a.circle.fill"
        case .friends: "person.2.fill"
        case .other: "ellipsis"
        case .x: "xmark"
        case .tv: "tv.fill"
        }
    }
}

/// NotificationPreference: what happened on the Lemora primer and the system prompt.
nonisolated enum NotificationPreference: String, Codable, Sendable {
    case notAsked, declinedPrimer, granted, denied
}
