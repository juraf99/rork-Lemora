import Foundation

nonisolated enum IngredientUnit: String, Codable, Sendable {
    case g, ml, unit, tbsp, tsp, cup, can, clove

    /// Quantity with its unit in the language picked in the app ("2 tbsp", "2 c. à soupe", "2 cdas").
    func format(_ quantity: Double) -> String {
        let locale = AppLanguage.current.locale
        let q = quantity.rounded(toPlaces: quantity < 10 ? 1 : 0)
        let number = q.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        switch self {
        case .g:
            if quantity >= 1000 { return "\((quantity / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(locale))) kg" }
            return "\(number) g"
        case .ml:
            if quantity >= 1000 { return "\((quantity / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(locale))) L" }
            return "\(number) ml"
        case .unit: return number
        case .tbsp: return quantity == 1 ? lemoraLocalized("1 tbsp") : lemoraL("%@ tbsp", "\(number)")
        case .tsp: return quantity == 1 ? lemoraLocalized("1 tsp") : lemoraL("%@ tsp", "\(number)")
        case .cup: return quantity == 1 ? lemoraLocalized("1 cup") : lemoraL("%@ cups", "\(number)")
        case .can: return quantity == 1 ? lemoraLocalized("1 can") : lemoraL("%@ cans", "\(number)")
        case .clove: return quantity == 1 ? lemoraLocalized("1 clove") : lemoraL("%@ cloves", "\(number)")
        }
    }
}

extension Double {
    nonisolated func rounded(toPlaces places: Int) -> Double {
        let m = pow(10, Double(places))
        return (self * m).rounded() / m
    }
}

nonisolated struct RecipeIngredient: Hashable, Sendable, Identifiable {
    var id: String { ingredientId }
    let ingredientId: String
    let rawText: String
    let quantity: Double
    let unit: IngredientUnit
    /// Estimated regular cost (CAD) of the quantity used. Development fixture value.
    let estimatedCost: Double?
}

nonisolated enum NutritionStatus: String, Codable, Sendable {
    case verified, estimated, unknown
}

nonisolated struct Nutrition: Hashable, Sendable {
    let calories: Int?
    let protein: Int?
    let carbs: Int?
    let fat: Int?
    let fiber: Int?
    let status: NutritionStatus
}

nonisolated enum RecipeTag: String, Codable, CaseIterable, Sendable {
    case highProtein, quick, mealPrep, budget, spicy, comfort, bowl, vegetarianFriendly

    var title: String {
        switch self {
        case .highProtein: lemoraLocalized("High Protein")
        case .quick: lemoraLocalized("Quick Meal")
        case .mealPrep: lemoraLocalized("Meal Prep")
        case .budget: lemoraLocalized("Budget Pick")
        case .spicy: lemoraLocalized("Spicy")
        case .comfort: lemoraLocalized("Comfort Food")
        case .bowl: lemoraLocalized("Healthy Bowl")
        case .vegetarianFriendly: lemoraLocalized("Veggie")
        }
    }
}

nonisolated enum RecipeSource: String, Codable, Sendable {
    case bitewiseOriginal, founderSubmitted, chefCollaboration, creatorCollaboration, external, generatedSuggestion

    var title: String {
        switch self {
        case .bitewiseOriginal: lemoraLocalized("Lemora Original")
        case .founderSubmitted: lemoraLocalized("Founder recipe")
        case .chefCollaboration: lemoraLocalized("Chef collaboration")
        case .creatorCollaboration: lemoraLocalized("Creator collaboration")
        case .external: lemoraLocalized("External recipe")
        case .generatedSuggestion: lemoraLocalized("Generated suggestion")
        }
    }
}

nonisolated struct Recipe: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let summary: String
    let imageName: String
    let cuisine: Cuisine
    let mealType: MealType
    let mainProtein: String
    let servings: Int
    let prepMinutes: Int
    let cookMinutes: Int
    let ingredients: [RecipeIngredient]
    let steps: [String]
    let nutrition: Nutrition
    let tags: Set<RecipeTag>
    let source: RecipeSource
    var verifiedDietKeys: Set<String> = []
    var rejectedDietKeys: Set<String> = []
    var identifiedAllergenKeys: Set<String> = []
    var possibleAllergenKeys: Set<String> = []
    var priceStatus: NutritionStatus = .estimated
    /// Estimated average regular price per serving by banner id (before deals).
    var storePricesPerServing: [String: Double] = [:]

    var totalMinutes: Int { prepMinutes + cookMinutes }

    static func == (lhs: Recipe, rhs: Recipe) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
