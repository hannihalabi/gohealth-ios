import Combine
import Foundation

// MARK: - Nutrients

/// Every nutrient Kost follows. The raw values are the keys the analyze-meal function answers with, so an analysis
/// maps straight across; keep them in step with NUTRIENTS in supabase/functions/analyze-meal.
enum NutrientKind: String, CaseIterable, Codable, Identifiable {
    case energy = "energy_kcal"
    case protein = "protein_g"
    case carbohydrate = "carbohydrate_g"
    case fat = "fat_g"
    case saturatedFat = "saturated_fat_g"
    case fiber = "fiber_g"
    case freeSugar = "free_sugar_g"
    case salt = "salt_g"
    case omega3 = "omega3_g"
    case vitaminA = "vitamin_a_ug"
    case vitaminD = "vitamin_d_ug"
    case vitaminE = "vitamin_e_mg"
    case vitaminK = "vitamin_k_ug"
    case vitaminC = "vitamin_c_mg"
    case thiamin = "thiamin_mg"
    case riboflavin = "riboflavin_mg"
    case niacin = "niacin_mg"
    case vitaminB6 = "vitamin_b6_mg"
    case folate = "folate_ug"
    case vitaminB12 = "vitamin_b12_ug"
    case calcium = "calcium_mg"
    case iron = "iron_mg"
    case magnesium = "magnesium_mg"
    case zinc = "zinc_mg"
    case potassium = "potassium_mg"
    case phosphorus = "phosphorus_mg"
    case selenium = "selenium_ug"
    case iodine = "iodine_ug"
    /// Not nutrients to reach, but what a meal can bring that shows in the night after.
    case alcohol = "alcohol_g"
    case caffeine = "caffeine_mg"

    var id: String { rawValue }

    static let vitamins: [NutrientKind] = [.vitaminA, .vitaminD, .vitaminE, .vitaminK, .vitaminC, .thiamin, .riboflavin,
                                           .niacin, .vitaminB6, .folate, .vitaminB12]
    static let minerals: [NutrientKind] = [.calcium, .iron, .magnesium, .zinc, .potassium, .phosphorus, .selenium, .iodine]
    /// What to keep under a ceiling.
    static let limits: [NutrientKind] = [.saturatedFat, .freeSugar, .salt]
    /// What the food should bring enough of: the micronutrients, fibre, omega-3 and protein.
    static let essentials: [NutrientKind] = vitamins + minerals + [.fiber, .omega3, .protein]

    var title: String {
        switch self {
        case .energy: "Energi"
        case .protein: "Protein"
        case .carbohydrate: "Kolhydrater"
        case .fat: "Fett"
        case .saturatedFat: "Mättat fett"
        case .fiber: "Kostfiber"
        case .freeSugar: "Fritt socker"
        case .salt: "Salt"
        case .omega3: "Omega-3"
        case .vitaminA: "Vitamin A"
        case .vitaminD: "Vitamin D"
        case .vitaminE: "Vitamin E"
        case .vitaminK: "Vitamin K"
        case .vitaminC: "Vitamin C"
        case .thiamin: "Tiamin (B1)"
        case .riboflavin: "Riboflavin (B2)"
        case .niacin: "Niacin (B3)"
        case .vitaminB6: "Vitamin B6"
        case .folate: "Folat"
        case .vitaminB12: "Vitamin B12"
        case .calcium: "Kalcium"
        case .iron: "Järn"
        case .magnesium: "Magnesium"
        case .zinc: "Zink"
        case .potassium: "Kalium"
        case .phosphorus: "Fosfor"
        case .selenium: "Selen"
        case .iodine: "Jod"
        case .alcohol: "Alkohol"
        case .caffeine: "Koffein"
        }
    }

    /// The short mark on a tile: the vitamin's letter or the mineral's chemical symbol.
    var symbol: String {
        switch self {
        case .energy: "kcal"
        case .protein: "Prot"
        case .carbohydrate: "Kolh"
        case .fat: "Fett"
        case .saturatedFat: "Mätt"
        case .fiber: "Fiber"
        case .freeSugar: "Sock"
        case .salt: "Salt"
        case .omega3: "ω-3"
        case .vitaminA: "A"
        case .vitaminD: "D"
        case .vitaminE: "E"
        case .vitaminK: "K"
        case .vitaminC: "C"
        case .thiamin: "B1"
        case .riboflavin: "B2"
        case .niacin: "B3"
        case .vitaminB6: "B6"
        case .folate: "B9"
        case .vitaminB12: "B12"
        case .calcium: "Ca"
        case .iron: "Fe"
        case .magnesium: "Mg"
        case .zinc: "Zn"
        case .potassium: "K"
        case .phosphorus: "P"
        case .selenium: "Se"
        case .iodine: "I"
        case .alcohol: "Alk"
        case .caffeine: "Koff"
        }
    }

    var unit: String {
        switch self {
        case .energy: "kcal"
        case .protein, .carbohydrate, .fat, .saturatedFat, .fiber, .freeSugar, .salt, .omega3, .alcohol: "g"
        case .vitaminA, .vitaminD, .vitaminK, .folate, .vitaminB12, .selenium, .iodine: "µg"
        case .vitaminE, .vitaminC, .thiamin, .riboflavin, .niacin, .vitaminB6, .calcium, .iron, .magnesium, .zinc,
             .potassium, .phosphorus, .caffeine: "mg"
        }
    }

    /// What the nutrient does, in a sentence.
    var role: String {
        switch self {
        case .energy: "Kroppens bränsle. Behovet beror på kroppsstorlek och hur mycket du rör dig."
        case .protein: "Bygger och underhåller muskler och andra vävnader."
        case .carbohydrate: "Kroppens huvudsakliga energikälla, särskilt för hjärnan och vid träning."
        case .fat: "Ger energi och behövs för att ta upp vitamin A, D, E och K."
        case .saturatedFat: "Höjer LDL-kolesterolet; bör vara under 10 procent av energin."
        case .fiber: "Ger mättnad och en jämnare blodsockerkurva, och föder tarmens bakterier."
        case .freeSugar: "Tillsatt socker samt socker i honung, sirap och juice; bör vara under 10 procent av energin."
        case .salt: "Höjer blodtrycket vid högt intag; högst 5,75 gram per dag."
        case .omega3: "Fleromättat fett som behövs för hjärta, hjärna och syn."
        case .vitaminA: "Behövs för synen, huden och immunförsvaret."
        case .vitaminD: "Hjälper kroppen att ta upp kalcium till skelettet. Svårt att få nog under vinterhalvåret."
        case .vitaminE: "Skyddar cellerna mot oxidation."
        case .vitaminK: "Behövs för att blodet ska kunna levra sig och för skelettet."
        case .vitaminC: "Behövs för immunförsvaret och ökar upptaget av järn från växtriket."
        case .thiamin: "Behövs för att omvandla kolhydrater till energi och för nervsystemet."
        case .riboflavin: "Behövs i ämnesomsättningen och för hud och slemhinnor."
        case .niacin: "Behövs för energiomsättningen i alla celler."
        case .vitaminB6: "Behövs för omsättningen av protein och för nervsystemet."
        case .folate: "Behövs för celldelning och blodbildning."
        case .vitaminB12: "Behövs för blodbildning och nervsystemet. Finns nästan bara i animaliska livsmedel."
        case .calcium: "Bygger skelett och tänder och behövs för muskler och nerver."
        case .iron: "Transporterar syre i blodet."
        case .magnesium: "Behövs för muskler, nerver och skelett."
        case .zinc: "Behövs för immunförsvaret, sårläkning och tillväxt."
        case .potassium: "Reglerar vätskebalansen och motverkar blodtryckshöjningen från salt."
        case .phosphorus: "Bygger skelett och tänder tillsammans med kalcium."
        case .selenium: "Ingår i kroppens försvar mot oxidation och i sköldkörtelns hormoner."
        case .iodine: "Behövs för sköldkörtelns hormoner, som styr ämnesomsättningen."
        case .alcohol: "Höjer pulsen under natten och gör sömnen ytligare, mer ju större mängden är."
        case .caffeine: "Gör dig piggare. Halva mängden kan finnas kvar i kroppen efter två till tio timmar."
        }
    }

    /// Where it is found in an everyday Swedish diet.
    var sources: String {
        switch self {
        case .energy: "All mat och dryck med fett, kolhydrater, protein eller alkohol."
        case .protein: "Fisk, kyckling, kött, ägg, mejeriprodukter, bönor, linser och tofu."
        case .carbohydrate: "Bröd, gryn, pasta, ris, potatis, frukt och baljväxter."
        case .fat: "Oljor, matfett, nötter, fet fisk, ost och kött."
        case .saturatedFat: "Smör, grädde, ost, korv, bakverk och kokosfett."
        case .fiber: "Fullkornsbröd, havregryn, baljväxter, grönsaker, frukt, bär och nötter."
        case .freeSugar: "Läsk, saft, juice, godis, bakverk, glass och sötade mejeriprodukter."
        case .salt: "Bröd, ost, chark, färdigmat, buljong och snacks."
        case .omega3: "Lax, sill, makrill, rapsolja, valnötter och linfrön."
        case .vitaminA: "Morötter, mörkgröna bladgrönsaker, matfett, mjölk, ost och lever."
        case .vitaminD: "Fet fisk, berikad mjölk och fil, matfett och ägg."
        case .vitaminE: "Rapsolja, nötter, frön, matfett och fullkorn."
        case .vitaminK: "Gröna bladgrönsaker, broccoli, kål och rapsolja."
        case .vitaminC: "Paprika, citrusfrukter, kiwi, bär, broccoli och kål."
        case .thiamin: "Fläskkött, fullkorn, havregryn, ärtor och bönor."
        case .riboflavin: "Mjölk, fil, yoghurt, ost, ägg och kött."
        case .niacin: "Kyckling, fisk, kött, fullkorn och nötter."
        case .vitaminB6: "Fisk, kyckling, potatis, bananer och fullkorn."
        case .folate: "Gröna bladgrönsaker, broccoli, baljväxter, citrusfrukter och fullkorn."
        case .vitaminB12: "Fisk, kött, mjölk, ost och ägg."
        case .calcium: "Mjölk, fil, yoghurt, ost och berikade växtdrycker."
        case .iron: "Kött, blodpudding, baljväxter, fullkorn och gröna bladgrönsaker."
        case .magnesium: "Fullkorn, nötter, frön, baljväxter och gröna grönsaker."
        case .zinc: "Kött, skaldjur, ost, fullkorn och baljväxter."
        case .potassium: "Potatis, grönsaker, frukt, baljväxter och mjölk."
        case .phosphorus: "Mejeriprodukter, kött, fisk, ägg och fullkorn."
        case .selenium: "Fisk, skaldjur, ägg, kött och pasta av durumvete."
        case .iodine: "Joderat salt, mjölk, fil, ägg, fisk och skaldjur."
        case .alcohol: "Vin, öl, cider och sprit."
        case .caffeine: "Kaffe, te, cola, energidryck och mörk choklad."
        }
    }

    /// The amount as on a label: "2 150", "3,4", "0,45".
    func format(_ value: Double) -> String {
        let digits = value >= 10 ? 0 : value >= 1 ? 1 : 2
        return value.formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "sv_SE")))
    }
}

/// Amounts of every nutrient, for a portion, a meal or a day. Nutrients not given count as nothing.
struct NutrientAmounts: Equatable {
    private var values: [NutrientKind: Double] = [:]

    static let zero = NutrientAmounts()

    init() {}

    init(_ values: [NutrientKind: Double]) {
        self.values = values.filter { $0.value.isFinite && $0.value > 0 }
    }

    /// From the analyze-meal answer or a stored meal, keyed by the nutrient's raw value. Unknown keys are left out.
    init(keyed: [String: Double]) {
        var values: [NutrientKind: Double] = [:]
        for (key, value) in keyed {
            if let kind = NutrientKind(rawValue: key) { values[kind] = value }
        }
        self.init(values)
    }

    subscript(_ kind: NutrientKind) -> Double {
        values[kind] ?? 0
    }

    var keyed: [String: Double] {
        Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) })
    }

    func scaled(_ factor: Double) -> NutrientAmounts {
        NutrientAmounts(values.mapValues { $0 * factor })
    }

    static func + (lhs: NutrientAmounts, rhs: NutrientAmounts) -> NutrientAmounts {
        NutrientAmounts(lhs.values.merging(rhs.values, uniquingKeysWith: +))
    }

    /// Share of the energy from protein, carbohydrate and fat, 0 to 1, by the label factors 4, 4 and 9 kcal per gram.
    var energyShares: (protein: Double, carbohydrate: Double, fat: Double)? {
        let protein = self[.protein] * 4, carbohydrate = self[.carbohydrate] * 4, fat = self[.fat] * 9
        let total = protein + carbohydrate + fat
        guard total > 0 else { return nil }
        return (protein / total, carbohydrate / total, fat / total)
    }
}

extension NutrientAmounts: Codable {
    init(from decoder: Decoder) throws {
        self.init(keyed: try decoder.singleValueContainer().decode([String: Double].self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(keyed)
    }
}

// MARK: - Food groups

/// The food groups of the Swedish dietary guidelines; keep in step with FOOD_GROUPS in analyze-meal.
enum FoodGroup: String, CaseIterable, Codable {
    case vegetables
    case fruitBerries = "fruit_berries"
    case legumes
    case potatoGrains = "potato_grains"
    case fishSeafood = "fish_seafood"
    case redMeat = "red_meat"
    case poultryEggs = "poultry_eggs"
    case dairy
    case nutsSeeds = "nuts_seeds"
    case fatsOils = "fats_oils"
    case sweets
    case drinks
    case other

    /// The plate model's three parts: half vegetables, a quarter potatoes or grains, a quarter protein.
    enum PlatePart: CaseIterable {
        case vegetables, starch, protein

        var title: String {
            switch self {
            case .vegetables: "Grönsaker"
            case .starch: "Potatis, ris, pasta, bröd"
            case .protein: "Fisk, kött, ägg, baljväxter"
            }
        }

        /// The part's share of the plate in the plate model.
        var ideal: Double { self == .vegetables ? 0.5 : 0.25 }
    }

    init(from decoder: Decoder) throws {
        self = FoodGroup(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }

    var title: String {
        switch self {
        case .vegetables: "Grönsaker"
        case .fruitBerries: "Frukt och bär"
        case .legumes: "Baljväxter"
        case .potatoGrains: "Potatis och spannmål"
        case .fishSeafood: "Fisk och skaldjur"
        case .redMeat: "Rött kött och chark"
        case .poultryEggs: "Fågel och ägg"
        case .dairy: "Mejeri"
        case .nutsSeeds: "Nötter och frön"
        case .fatsOils: "Matfett och oljor"
        case .sweets: "Sött och bakverk"
        case .drinks: "Drycker"
        case .other: "Övrigt"
        }
    }

    var platePart: PlatePart? {
        switch self {
        case .vegetables, .fruitBerries: .vegetables
        case .potatoGrains: .starch
        case .fishSeafood, .redMeat, .poultryEggs, .legumes: .protein
        default: nil
        }
    }

    /// Counts towards the 500 grams of vegetables, fruit, berries and legumes a day.
    var isProduce: Bool { self == .vegetables || self == .fruitBerries || self == .legumes }
}

// MARK: - Meals

enum MealConfidence: String, Codable {
    case low, medium, high

    var title: String {
        switch self {
        case .low: "Osäker uppskattning"
        case .medium: "Ungefärlig uppskattning"
        case .high: "Säker uppskattning"
        }
    }
}

enum MealOccasion: String, CaseIterable {
    case breakfast, lunch, dinner, snack

    var title: String {
        switch self {
        case .breakfast: "Frukost"
        case .lunch: "Lunch"
        case .dinner: "Middag"
        case .snack: "Mellanmål"
        }
    }

    var symbol: String {
        switch self {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon"
        case .snack: "cup.and.saucer"
        }
    }

    /// From the time of day: breakfast until half past ten, lunch until half past two, dinner from five to nine.
    init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (parts.hour ?? 12) * 60 + (parts.minute ?? 0)
        switch minutes {
        case 240..<630: self = .breakfast
        case 630..<870: self = .lunch
        case 1020..<1260: self = .dinner
        default: self = .snack
        }
    }
}

struct MealItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var portion: String
    /// The estimated weight of the portion, before the patient's adjustment.
    var grams: Double
    var group: FoodGroup
    /// For the estimated portion.
    var nutrients: NutrientAmounts
    /// The patient's adjustment of the portion: 0.5 is half of it, 2 twice as much.
    var scale: Double = 1

    var eatenGrams: Double { grams * scale }
    var eaten: NutrientAmounts { nutrients.scaled(scale) }
}

struct Meal: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var title: String
    var items: [MealItem]
    var confidence: MealConfidence
    var notes: String = ""
    var hasPhoto = false

    var occasion: MealOccasion { MealOccasion(date: date) }

    var totals: NutrientAmounts { items.reduce(.zero) { $0 + $1.eaten } }

    func grams(_ group: FoodGroup) -> Double {
        items.filter { $0.group == group }.reduce(0) { $0 + $1.eatenGrams }
    }

    var produceGrams: Double { items.filter(\.group.isProduce).reduce(0) { $0 + $1.eatenGrams } }

    /// The plate as the plate model sees it: each part's share of the weight on the plate's three parts.
    var plate: [FoodGroup.PlatePart: Double] {
        var grams: [FoodGroup.PlatePart: Double] = [:]
        for item in items {
            if let part = item.group.platePart { grams[part, default: 0] += item.eatenGrams }
        }
        let total = grams.values.reduce(0, +)
        guard total > 0 else { return [:] }
        return grams.mapValues { $0 / total }
    }
}

// MARK: - The analysis

/// The answer from the analyze-meal function.
struct MealAnalysis: Decodable, Equatable {
    struct Item: Decodable, Equatable {
        let name: String
        let portion: String
        let grams: Double
        let group: FoodGroup
        let nutrients: NutrientAmounts

        enum CodingKeys: String, CodingKey {
            case name, portion, grams, nutrients
            case group = "food_group"
        }
    }

    let isFood: Bool
    let title: String
    let confidence: MealConfidence
    let items: [Item]
    let notes: String

    enum CodingKeys: String, CodingKey {
        case items, notes, confidence
        case isFood = "is_food"
        case title = "meal_title"
    }

    static func decode(_ data: Data) throws -> MealAnalysis {
        try JSONDecoder().decode(MealAnalysis.self, from: data)
    }

    func meal(at date: Date, id: UUID = UUID(), hasPhoto: Bool) -> Meal {
        Meal(id: id, date: date, title: title.isEmpty ? "Måltid" : title,
             items: items.map { MealItem(name: $0.name, portion: $0.portion, grams: $0.grams, group: $0.group,
                                         nutrients: $0.nutrients) },
             confidence: confidence, notes: notes, hasPhoto: hasPhoto)
    }
}

enum MealAnalysisError: LocalizedError, Equatable {
    case notFood(String)
    case quotaExceeded
    case declined
    case busy
    /// No answer within the time the server or the phone waits.
    case tooSlow
    case rejectedImage
    /// The photo is not on the phone and could not be fetched from iCloud.
    case missingPhoto
    case signedOut
    case offline
    case unavailable

    /// From the function's HTTP status.
    init(status: Int) {
        switch status {
        case 429: self = .quotaExceeded
        case 422: self = .declined
        case 503: self = .busy
        case 504: self = .tooSlow
        case 400, 413: self = .rejectedImage
        case 401: self = .signedOut
        default: self = .unavailable
        }
    }

    /// From whatever stopped the analysis; nil when it was called off.
    init?(_ error: Error) {
        switch error {
        case let error as MealAnalysisError: self = error
        case is CancellationError: return nil
        case let error as URLError:
            switch error.code {
            case .cancelled: return nil
            case .timedOut: self = .tooSlow
            case .userAuthenticationRequired: self = .signedOut
            default: self = .offline
            }
        default: self = .unavailable
        }
    }

    /// Whether the same photo can go better in a while.
    var isWorthRetrying: Bool {
        switch self {
        case .busy, .tooSlow, .missingPhoto, .offline, .unavailable, .declined: true
        case .notFood, .quotaExceeded, .rejectedImage, .signedOut: false
        }
    }

    /// Whether a few words about the food can help where the photo did not.
    var describingHelps: Bool {
        if case .notFood = self { true } else { false }
    }

    var errorDescription: String? {
        switch self {
        case .notFood(let notes):
            notes.isEmpty ? "Bilden verkar inte visa någon mat eller dryck." : notes
        case .quotaExceeded: "Du har analyserat 40 måltider det senaste dygnet. Försök igen senare."
        case .declined: "Bilden kunde inte analyseras. Prova en annan bild."
        case .busy: "Analysen är tillfälligt överbelastad. Försök igen om en stund."
        case .tooSlow: "Analysen tog för lång tid. Bilden finns kvar, så försök igen."
        case .rejectedImage: "Bilden kunde inte läsas. Prova att ta en ny bild."
        case .missingPhoto: "Bilden kunde inte hämtas. Ligger den i iCloud behövs internet. Försök igen eller välj en annan bild."
        case .signedOut: "Din inloggning har gått ut. Logga ut och in igen i GoHealth och försök sedan på nytt."
        case .offline: "Ingen anslutning. Kontrollera internet och försök igen."
        case .unavailable: "Analysen är inte tillgänglig just nu. Försök igen senare."
        }
    }
}

/// When a photo was taken, from the camera's own mark in it, so yesterday's dinner chosen today lands on yesterday.
enum MealPhotoTime {
    /// `text` is EXIF's "2026:12:24 18:32:10" in the time where the photo was taken; `offset` its "+01:00", when there is
    /// one. nil for a photo without a time, or with one that is after `now` or more than a year back: a camera that was
    /// never set.
    static func parse(_ text: String?, offset: String?, now: Date, timeZone: TimeZone = .current) -> Date? {
        guard let text else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.isLenient = false
        var date: Date?
        if let offset, !offset.isEmpty {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
            date = formatter.date(from: text + offset)
        }
        if date == nil {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            date = formatter.date(from: text)
        }
        guard let date, date <= now.addingTimeInterval(60), date > now.addingTimeInterval(-365 * 86_400) else { return nil }
        return min(date, now)
    }
}

// MARK: - Reference values

/**
 The Nordic Nutrition Recommendations 2023 as Livsmedelsverket gives them (Referensvärden för energi och näringsämnen,
 revised June 2025): recommended or adequate intake per day for adults by sex and age, energy at a medium activity
 level (PAL 1.6). Without a stated sex the two are averaged; without an age, 25–50 years is used.
 */
struct NutritionReference: Equatable {
    enum Sex: Equatable { case female, male, unspecified }

    let sex: Sex
    let age: Int

    init(sex: Sex, age: Int?) {
        self.sex = sex
        self.age = min(max(age ?? 35, 18), 110)
    }

    /// 18–24, 25–50, 51–70 and over 70 years.
    private var band: Int { age <= 24 ? 0 : age <= 50 ? 1 : age <= 70 ? 2 : 3 }

    private func pick(_ female: [Double], _ male: [Double]) -> Double {
        switch sex {
        case .female: female[band]
        case .male: male[band]
        case .unspecified: (female[band] + male[band]) / 2
        }
    }

    private func pick(_ female: Double, _ male: Double) -> Double {
        pick(Array(repeating: female, count: 4), Array(repeating: male, count: 4))
    }

    var energyMegajoules: Double { pick([9.4, 9.0, 8.3, 8.2], [11.8, 11.3, 10.3, 10.1]) }
    var energyKcal: Double { energyMegajoules * 239 }
    /// The reference body weight behind the values, at BMI 23.
    var weight: Double { pick([64.2, 64.1, 62.5, 60.6], [75.2, 74.8, 73.0, 70.6]) }

    func goal(_ kind: NutrientKind) -> NutrientGoal {
        switch kind {
        case .energy: .around(energyKcal)
        case .protein: .atLeast(0.83 * weight)
        case .carbohydrate: .around(energyKcal * 0.525 / 4)
        case .fat: .around(energyKcal * 0.325 / 9)
        case .saturatedFat: .atMost(energyKcal * 0.10 / 9)
        case .fiber: .atLeast(pick(25, 35))
        case .freeSugar: .atMost(energyKcal * 0.10 / 4)
        case .salt: .atMost(5.75)
        case .omega3: .atLeast(energyKcal * 0.01 / 9)
        case .vitaminA: .atLeast(pick([700, 700, 700, 650], [800, 800, 800, 750]))
        case .vitaminD: .atLeast(age >= 75 ? 20 : 10)
        case .vitaminE: .atLeast(pick([10, 10, 9, 9], [11, 11, 11, 11]))
        case .vitaminK: .atLeast(pick([65, 65, 60, 60], [75, 75, 70, 70]))
        case .vitaminC: .atLeast(pick(95, 110))
        case .thiamin: .atLeast(0.1 * energyMegajoules)
        case .riboflavin: .atLeast(1.6)
        case .niacin: .atLeast(1.6 * energyMegajoules)
        case .vitaminB6: .atLeast(pick([1.6, 1.6, 1.6, 1.6], [1.8, 1.8, 1.8, 1.7]))
        case .folate: .atLeast(330)
        case .vitaminB12: .atLeast(4)
        case .calcium: .atLeast(age <= 24 ? 1000 : 950)
        case .iron: .atLeast(pick([15, 15, 8, 7], [9, 9, 9, 9]))
        case .magnesium: .atLeast(pick(300, 350))
        case .zinc: .atLeast(pick([9.7, 9.7, 9.5, 9.3], [12.7, 12.7, 12.4, 12.1]))
        case .potassium: .atLeast(3500)
        case .phosphorus: .atLeast(age <= 24 ? 550 : 520)
        case .selenium: .atLeast(pick([75, 75, 75, 75], [90, 90, 90, 85]))
        case .iodine: .atLeast(150)
        // NNR 2023 finds no safe amount of alcohol; for the few who drink, a small glass a day is the most here.
        case .alcohol: .atMost(10)
        // EFSA 2015: up to 400 mg a day is safe for adults.
        case .caffeine: .atMost(400)
        }
    }

    /// Vegetables, fruit, berries and legumes a day, from the Swedish dietary guidelines.
    static let produceGrams: Double = 500
}

enum NutrientGoal: Equatable {
    /// A recommended or adequate intake to reach.
    case atLeast(Double)
    /// A ceiling to stay under.
    case atMost(Double)
    /// A reference that varies from person to person, such as energy.
    case around(Double)

    var amount: Double {
        switch self {
        case .atLeast(let value), .atMost(let value), .around(let value): value
        }
    }

    var isLimit: Bool { if case .atMost = self { true } else { false } }

    /// The intake as a share of the goal: 1 is the recommended intake, or the ceiling for a limit.
    func ratio(_ intake: Double) -> Double { amount > 0 ? intake / amount : 0 }

    /// "minst 10 µg", "högst 5,75 g", "cirka 2 150 kcal".
    func label(_ kind: NutrientKind) -> String {
        let value = kind == .salt ? "5,75" : kind.format(amount)
        switch self {
        case .atLeast: return "minst \(value) \(kind.unit)"
        case .atMost: return "högst \(value) \(kind.unit)"
        case .around: return "cirka \(value) \(kind.unit)"
        }
    }
}

// MARK: - The log

/// The meals over days and weeks. Weeks run Monday to Sunday.
struct NutritionLog {
    let meals: [Meal]
    let calendar: Calendar

    init(meals: [Meal], calendar: Calendar = .current) {
        self.meals = meals.sorted { $0.date > $1.date }
        var calendar = calendar
        calendar.firstWeekday = 2
        self.calendar = calendar
    }

    func meals(on day: Date) -> [Meal] {
        meals.filter { calendar.isDate($0.date, inSameDayAs: day) }
    }

    func meals(in interval: DateInterval) -> [Meal] {
        meals.filter { $0.date >= interval.start && $0.date < interval.end }
    }

    static func total(_ meals: [Meal]) -> NutrientAmounts {
        meals.reduce(.zero) { $0 + $1.totals }
    }

    /// Monday this week until now.
    func thisWeek(now: Date) -> DateInterval {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        return DateInterval(start: start, end: max(now, start))
    }

    func lastWeek(now: Date) -> DateInterval {
        let start = thisWeek(now: now).start
        let earlier = calendar.date(byAdding: .day, value: -7, to: start) ?? start
        return DateInterval(start: earlier, end: start)
    }

    /// The seven days up to and including today.
    func lastSevenDays(now: Date) -> DateInterval {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let start = calendar.date(byAdding: .day, value: -7, to: end) ?? end
        return DateInterval(start: start, end: end)
    }

    /// The days in an interval that have at least one meal.
    func loggedDays(in interval: DateInterval) -> Int {
        Set(meals(in: interval).map { calendar.startOfDay(for: $0.date) }).count
    }

    /// The average day over the days with meals in the interval; nil without meals.
    func averageDay(in interval: DateInterval) -> NutrientAmounts? {
        let days = loggedDays(in: interval)
        guard days > 0 else { return nil }
        return Self.total(meals(in: interval)).scaled(1 / Double(days))
    }

    func averageProduce(in interval: DateInterval) -> Double? {
        let days = loggedDays(in: interval)
        guard days > 0 else { return nil }
        return meals(in: interval).reduce(0) { $0 + $1.produceGrams } / Double(days)
    }

    /// Each day of the week the interval starts in, Monday first, with its meals' totals.
    func weekDays(startingAt start: Date) -> [(day: Date, totals: NutrientAmounts?)] {
        (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let meals = meals(on: day)
            return (day, meals.isEmpty ? nil : Self.total(meals))
        }
    }

    /// Meal times as days, newest first.
    func days() -> [(day: Date, meals: [Meal])] {
        let grouped = Dictionary(grouping: meals) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!.sorted { $0.date < $1.date }) }
    }
}

// MARK: - The diet score

/**
 GoHealth's diet score, 0 to 100, from the photographed meals. It looks at the food's quality per energy, so a day
 with a meal not photographed does not lower it: a nutrient is compared with its recommended intake per kilocalorie of
 the reference energy intake, as nutrient density scores do. Nutrient density 45, the limits (salt, saturated fat
 and free sugar) 25, the energy split between protein, carbohydrate and fat 15, and vegetables, fruit and legumes 15.
 Not a medical assessment.
 */
struct NutritionScore: Equatable {
    struct Factor: Equatable, Identifiable {
        let title: String
        let value: String
        /// 0 to 1: how much of the factor's weight the meals earned.
        let share: Double
        let weight: Double
        var id: String { title }
    }

    let total: Int
    let factors: [Factor]
    /// The essential nutrient furthest from its recommended intake per energy, if any is short.
    let weakest: NutrientKind?

    var rating: String { Self.rating(Double(total) / 100) }

    static func rating(_ share: Double) -> String {
        switch share {
        case 0.85...: "Utmärkt"
        case 0.7..<0.85: "Bra"
        case 0.5..<0.7: "Ganska bra"
        default: "Svagt"
        }
    }

    /// The least to score: two meals with 500 kcal together.
    static func make(_ meals: [Meal], reference: NutritionReference) -> NutritionScore? {
        let total = NutritionLog.total(meals)
        let energy = total[.energy]
        guard meals.count >= 2, energy >= 500 else { return nil }

        /// The intake per kilocalorie against the goal per kilocalorie of the reference energy.
        func density(_ amount: Double, goal: Double) -> Double {
            goal > 0 ? (amount / energy) / (goal / reference.energyKcal) : 0
        }

        let essentials = NutrientKind.essentials.map { kind in
            (kind, density(total[kind], goal: reference.goal(kind).amount))
        }
        let covered = essentials.filter { $0.1 >= 1 }.count
        // Squared, so a nutrient at half its intake earns a quarter: falling short should show.
        let densityShare = essentials.reduce(0) { $0 + pow(min($1.1, 1), 2) } / Double(essentials.count)
        let weakest = essentials.filter { $0.1 < 0.8 }.min { $0.1 < $1.1 }?.0

        let limits = NutrientKind.limits.map { kind in (kind, density(total[kind], goal: reference.goal(kind).amount)) }
        let over = limits.filter { $0.1 > 1 }.map(\.0)
        // Full marks at the ceiling, none at 75 percent over it.
        let limitShare = limits.reduce(0) { $0 + min(1, max(0, 1 - ($1.1 - 1) / 0.75)) } / Double(limits.count)
        let limitValue = over.isEmpty
            ? "Inom gränserna"
            : over.map { $0.title.lowercased() }.joined(separator: ", ").capitalizedFirst + " över"

        var balanceShare = 0.0, balanceValue = ""
        if let shares = total.energyShares {
            let parts = [(shares.protein * 100, 10.0, 20.0), (shares.carbohydrate * 100, 45.0, 60.0), (shares.fat * 100, 25.0, 40.0)]
            balanceShare = parts.reduce(0) { sum, part in
                let off = part.0 < part.1 ? part.1 - part.0 : part.0 > part.2 ? part.0 - part.2 : 0
                return sum + max(0, 1 - off / 10)
            } / 3
            balanceValue = "P \(Int(parts[0].0.rounded())) · K \(Int(parts[1].0.rounded())) · F \(Int(parts[2].0.rounded())) E%"
        }

        let produce = meals.reduce(0) { $0 + $1.produceGrams }
        let produceRatio = density(produce, goal: NutritionReference.produceGrams)
        let produceEquivalent = produceRatio * NutritionReference.produceGrams

        let factors = [
            Factor(title: "Näringstäthet", value: "\(covered) av \(essentials.count) räcker per kalori", share: densityShare,
                   weight: 45),
            Factor(title: "Salt, mättat fett och socker", value: limitValue, share: limitShare, weight: 25),
            Factor(title: "Energifördelning", value: balanceValue, share: balanceShare, weight: 15),
            Factor(title: "Grönsaker, frukt och baljväxter",
                   value: "≈ \(Int((produceEquivalent / 10).rounded()) * 10) g per dag", share: min(1, produceRatio), weight: 15)
        ]
        let weights = factors.reduce(0) { $0 + $1.weight }
        let earned = factors.reduce(0) { $0 + $1.share * $1.weight }
        return NutritionScore(total: Int((earned / weights * 100).rounded()), factors: factors, weakest: weakest)
    }
}

/// What Hälsobetyg shows for the diet: the score for the last seven days and how it went day by day.
struct NutritionGradeSnapshot: Equatable {
    let score: Int
    /// Day scores over the last seven days, oldest first, for the days with at least two meals.
    let trend: [Double]
    let meals: Int
    let weakest: NutrientKind?

    static func make(_ log: NutritionLog, reference: NutritionReference, now: Date) -> NutritionGradeSnapshot? {
        let week = log.lastSevenDays(now: now)
        let meals = log.meals(in: week)
        guard let score = NutritionScore.make(meals, reference: reference) else { return nil }
        let trend = (0..<7).reversed().compactMap { back -> Double? in
            guard let day = log.calendar.date(byAdding: .day, value: -back, to: now) else { return nil }
            return NutritionScore.make(log.meals(on: day), reference: reference).map { Double($0.total) }
        }
        return NutritionGradeSnapshot(score: score.total, trend: trend, meals: meals.count, weakest: score.weakest)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - The store

/// The patient's meals, kept on this iPhone only: one file per account, and the photos beside it. The test profile
/// keeps example meals in memory.
@MainActor
final class MealStore: ObservableObject {
    @Published private(set) var meals: [Meal] = []
    @Published private(set) var isLoaded = false
    @Published private(set) var loadFailed = false

    let isBeta: Bool
    private let accountID: UUID
    private var testPhotos: [UUID: Data] = [:]

    init(accountID: UUID, isBeta: Bool, now: Date = .now) {
        self.accountID = accountID
        self.isBeta = isBeta
        if isBeta {
            meals = NutritionSamples.meals(now: now)
            isLoaded = true
        }
    }

    func load() {
        guard !isLoaded else { return }
        do {
            let data = try Data(contentsOf: try folder().appendingPathComponent("meals.json"))
            meals = try Self.decoder.decode([Meal].self, from: data).sorted { $0.date > $1.date }
            isLoaded = true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            isLoaded = true
        } catch {
            loadFailed = true
        }
        if isLoaded { loadFailed = false }
    }

    /// Adds the meal, or replaces it when it is already kept. A photo given is kept with it.
    func save(_ meal: Meal, photo: Data? = nil) throws {
        var updated = meals.filter { $0.id != meal.id }
        updated.append(meal)
        if let photo {
            if isBeta {
                testPhotos[meal.id] = photo
            } else {
                try prepareFolder()
                try photo.write(to: try photoURL(meal.id), options: [.atomic, .completeFileProtection])
            }
        }
        try replace(updated)
    }

    func remove(_ meal: Meal) throws {
        try replace(meals.filter { $0.id != meal.id })
        if isBeta {
            testPhotos[meal.id] = nil
        } else if let url = try? photoURL(meal.id) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func photo(for meal: Meal) -> Data? {
        guard meal.hasPhoto else { return nil }
        if isBeta { return testPhotos[meal.id] }
        return (try? photoURL(meal.id)).flatMap { try? Data(contentsOf: $0) }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// The account's folder carries the account ID, so deleting the account on this iPhone removes it.
    private func folder() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Meals", isDirectory: true)
            .appendingPathComponent(accountID.uuidString, isDirectory: true)
    }

    private func photoURL(_ meal: UUID) throws -> URL {
        try folder().appendingPathComponent("\(meal.uuidString).jpg")
    }

    private func prepareFolder() throws {
        var folder = try folder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try folder.setResourceValues(attributes)
    }

    private func replace(_ updated: [Meal]) throws {
        guard isLoaded else { throw CocoaError(.fileReadUnknown) }
        if !isBeta {
            try prepareFolder()
            try Self.encoder.encode(updated).write(to: try folder().appendingPathComponent("meals.json"),
                                                   options: [.atomic, .completeFileProtection])
        }
        meals = updated.sorted { $0.date > $1.date }
    }
}
