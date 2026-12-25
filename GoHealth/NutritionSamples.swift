import Foundation

/// Example meals for the test profile, and the analysis it gets instead of the real one. Values per 100 g are typical
/// Swedish values, rounded; they are there to show the views, not to look anything up.
enum NutritionSamples {
    private struct Food {
        let name: String
        let group: FoodGroup
        /// Per 100 g, in the order of NutrientKind.allCases; alcohol and caffeine, last, only where there is any.
        let per100: [Double]

        func item(_ grams: Double, _ portion: String) -> MealAnalysis.Item {
            var values: [NutrientKind: Double] = [:]
            for (kind, value) in zip(NutrientKind.allCases, per100) { values[kind] = value * grams / 100 }
            return MealAnalysis.Item(name: name, portion: portion, grams: grams, group: group, nutrients: NutrientAmounts(values))
        }
    }

    // energy, protein, carbohydrate, fat, saturated, fibre, free sugar, salt, omega-3,
    // A, D, E, K, C, B1, B2, B3, B6, folate, B12, Ca, Fe, Mg, Zn, K, P, Se, I, alcohol, caffeine
    private static let porridge = Food(name: "Havregrynsgröt", group: .potatoGrains, per100: [
        62, 2.2, 9.7, 1.2, 0.2, 1.7, 0, 0.25, 0.02, 0, 0, 0.1, 0.3, 0, 0.08, 0.02, 0.9, 0.02, 5, 0, 9, 0.7, 23, 0.6, 63, 68, 0.5, 10])
    private static let milk = Food(name: "Mellanmjölk", group: .dairy, per100: [
        46, 3.5, 4.9, 1.5, 0.9, 0, 0, 0.1, 0.01, 20, 1.0, 0.03, 0.3, 1, 0.04, 0.17, 0.9, 0.04, 5, 0.4, 120, 0.02, 11, 0.4, 155, 95, 1.5, 15])
    private static let blueberries = Food(name: "Blåbär", group: .fruitBerries, per100: [
        51, 0.7, 10, 0.6, 0.03, 2.5, 0, 0, 0.06, 3, 0, 1.9, 19, 15, 0.03, 0.04, 0.4, 0.05, 6, 0, 15, 0.4, 6, 0.2, 80, 13, 0.1, 0])
    private static let bread = Food(name: "Fullkornsbröd", group: .potatoGrains, per100: [
        240, 9, 40, 3.5, 0.6, 7, 3, 1.0, 0.2, 0, 0, 0.8, 3, 0, 0.25, 0.1, 3.5, 0.15, 45, 0, 40, 2.5, 70, 1.8, 250, 200, 5, 5])
    private static let spread = Food(name: "Matfett 70 %", group: .fatsOils, per100: [
        630, 0.3, 0.5, 70, 25, 0, 0, 1.3, 2.5, 800, 10, 10, 30, 0, 0, 0, 0, 0, 0, 0, 10, 0.1, 1, 0.1, 20, 15, 0, 2])
    private static let cheese = Food(name: "Hårdost 28 %", group: .dairy, per100: [
        350, 26, 0, 28, 17, 0, 0, 1.6, 0.3, 280, 0.3, 0.6, 10, 0, 0.03, 0.3, 6, 0.08, 20, 1.6, 800, 0.2, 30, 4, 90, 550, 12, 25])
    private static let pepper = Food(name: "Paprika", group: .vegetables, per100: [
        31, 1, 6, 0.3, 0.05, 2, 0, 0, 0.03, 160, 0, 1.6, 5, 130, 0.05, 0.09, 1.0, 0.3, 46, 0, 7, 0.4, 12, 0.25, 210, 26, 0.1, 0])
    private static let egg = Food(name: "Kokt ägg", group: .poultryEggs, per100: [
        140, 12.5, 0.3, 10, 2.8, 0, 0, 0.35, 0.15, 160, 2.0, 1.5, 0.3, 0, 0.06, 0.45, 3.5, 0.13, 45, 1.5, 50, 1.8, 12, 1.2, 135, 190, 25, 40])
    private static let juice = Food(name: "Apelsinjuice", group: .drinks, per100: [
        45, 0.7, 10, 0.2, 0, 0.3, 8.5, 0, 0.01, 5, 0, 0.1, 0.1, 40, 0.08, 0.02, 0.4, 0.05, 25, 0, 10, 0.1, 10, 0.05, 180, 15, 0.1, 0])
    private static let coffee = Food(name: "Kaffe med mjölk", group: .drinks, per100: [
        8, 0.5, 0.7, 0.2, 0.1, 0, 0, 0.01, 0, 2, 0.1, 0, 0.2, 0, 0, 0.1, 0.8, 0, 2, 0.04, 15, 0.05, 8, 0.03, 100, 10, 0.1, 2, 0, 45])
    private static let wine = Food(name: "Rödvin", group: .drinks, per100: [
        80, 0.1, 2.5, 0, 0, 0, 0.3, 0.01, 0, 0, 0, 0, 0.4, 0, 0, 0.03, 0.2, 0.05, 1, 0, 8, 0.5, 11, 0.1, 115, 20, 0, 0, 10, 0])
    private static let salmon = Food(name: "Ugnsbakad lax", group: .fishSeafood, per100: [
        210, 22, 0, 13, 2.5, 0, 0, 0.15, 2.3, 15, 7, 3, 0.5, 0, 0.2, 0.1, 12, 0.6, 25, 3.2, 12, 0.3, 28, 0.4, 360, 250, 25, 15])
    private static let potato = Food(name: "Kokt potatis", group: .potatoGrains, per100: [
        77, 2, 16, 0.1, 0.03, 1.6, 0, 0.2, 0.01, 0, 0, 0.05, 2, 10, 0.08, 0.03, 1.5, 0.25, 20, 0, 6, 0.4, 20, 0.3, 380, 45, 0.3, 5])
    private static let broccoli = Food(name: "Broccoli", group: .vegetables, per100: [
        35, 2.8, 4, 0.4, 0.08, 3.3, 0, 0.05, 0.1, 75, 0, 1.4, 140, 65, 0.06, 0.12, 0.9, 0.2, 108, 0, 40, 0.7, 21, 0.45, 290, 67, 1.6, 1])
    private static let chicken = Food(name: "Stekt kycklingfilé", group: .poultryEggs, per100: [
        165, 31, 0, 4, 1.1, 0, 0, 0.5, 0.05, 9, 0.3, 0.3, 1, 0, 0.08, 0.12, 19, 0.6, 5, 0.3, 12, 0.6, 30, 0.9, 330, 230, 25, 5])
    private static let rice = Food(name: "Kokt ris", group: .potatoGrains, per100: [
        130, 2.6, 28, 0.3, 0.1, 0.4, 0, 0.2, 0.01, 0, 0, 0.05, 0, 0, 0.02, 0.01, 1.0, 0.05, 3, 0, 3, 0.2, 12, 0.5, 35, 40, 7, 5])
    private static let salad = Food(name: "Grönsallad med tomat och gurka", group: .vegetables, per100: [
        18, 0.9, 2.8, 0.2, 0.03, 1.3, 0, 0.01, 0.03, 90, 0, 0.5, 60, 15, 0.04, 0.04, 0.6, 0.08, 40, 0, 25, 0.5, 11, 0.2, 230, 28, 0.3, 1])
    private static let oil = Food(name: "Rapsolja", group: .fatsOils, per100: [
        884, 0, 0, 100, 7, 0, 0, 0, 9, 0, 0, 18, 70, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    private static let lentilSoup = Food(name: "Linssoppa", group: .legumes, per100: [
        90, 5, 12, 2, 0.3, 2.5, 0.5, 0.8, 0.15, 120, 0, 0.5, 4, 3, 0.1, 0.04, 1.0, 0.1, 40, 0, 18, 1.5, 22, 0.7, 230, 80, 1.5, 10])
    private static let pasta = Food(name: "Kokt pasta", group: .potatoGrains, per100: [
        150, 5.5, 30, 0.8, 0.15, 1.8, 0, 0.2, 0.02, 0, 0, 0.1, 0.1, 0, 0.03, 0.02, 1.7, 0.05, 7, 0, 7, 0.5, 18, 0.5, 45, 58, 26, 5])
    private static let bolognese = Food(name: "Köttfärssås", group: .redMeat, per100: [
        140, 10, 6, 8, 3.2, 1.3, 2, 0.9, 0.05, 60, 0.2, 0.8, 5, 6, 0.06, 0.12, 4, 0.2, 12, 1.1, 20, 1.4, 18, 2.4, 330, 110, 5, 8])
    private static let meatballs = Food(name: "Köttbullar", group: .redMeat, per100: [
        240, 14, 8, 17, 7, 0.5, 0.5, 1.5, 0.1, 10, 0.3, 0.4, 3, 0, 0.25, 0.18, 6, 0.2, 8, 1.2, 30, 1.5, 18, 2.7, 250, 160, 8, 20])
    private static let mash = Food(name: "Potatismos", group: .potatoGrains, per100: [
        100, 2, 14, 4, 2.3, 1.3, 0, 0.6, 0.03, 40, 0.2, 0.2, 2, 7, 0.08, 0.05, 1.3, 0.2, 15, 0.1, 30, 0.3, 18, 0.3, 320, 50, 0.5, 10])
    private static let lingon = Food(name: "Rårörda lingon", group: .other, per100: [
        190, 0.3, 45, 0.4, 0, 2.5, 40, 0, 0.05, 2, 0, 1.0, 6, 4, 0.01, 0.01, 0.2, 0.02, 2, 0, 15, 0.3, 5, 0.1, 60, 8, 0, 0])
    private static let creamSauce = Food(name: "Gräddsås", group: .other, per100: [
        120, 2, 6, 10, 6, 0, 0.5, 1.0, 0.05, 80, 0.1, 0.2, 2, 0, 0.02, 0.1, 0.6, 0.03, 4, 0.2, 50, 0.1, 7, 0.3, 90, 50, 1, 8])
    private static let yoghurt = Food(name: "Naturell yoghurt 3 %", group: .dairy, per100: [
        60, 3.5, 4, 3, 1.9, 0, 0, 0.1, 0.02, 30, 0.5, 0.05, 0.3, 1, 0.04, 0.18, 0.9, 0.05, 10, 0.4, 120, 0.05, 12, 0.5, 160, 100, 1.5, 15])
    private static let muesli = Food(name: "Müsli", group: .potatoGrains, per100: [
        400, 10, 60, 10, 1.5, 8, 12, 0.1, 0.3, 0, 0, 4, 5, 0, 0.35, 0.15, 4, 0.2, 40, 0, 60, 3.5, 120, 2.5, 400, 330, 5, 2])
    private static let banana = Food(name: "Banan", group: .fruitBerries, per100: [
        95, 1.1, 21, 0.3, 0.1, 1.9, 0, 0, 0.03, 3, 0, 0.1, 0.5, 9, 0.03, 0.07, 0.8, 0.35, 20, 0, 5, 0.3, 27, 0.15, 360, 22, 1, 0])
    private static let shrimp = Food(name: "Räkor", group: .fishSeafood, per100: [
        80, 18, 0, 1, 0.2, 0, 0, 1.8, 0.3, 0, 0.1, 1.7, 0, 0, 0.02, 0.03, 4, 0.1, 10, 1.5, 70, 0.3, 35, 1.1, 150, 200, 35, 50])
    private static let mayonnaise = Food(name: "Majonnäs", group: .fatsOils, per100: [
        700, 1, 2, 77, 6, 0, 1, 1.2, 7, 20, 0.2, 15, 50, 0, 0, 0, 0, 0, 2, 0.2, 10, 0.2, 1, 0.1, 15, 20, 1, 3])
    private static let bun = Food(name: "Kanelbulle", group: .sweets, per100: [
        360, 7, 50, 14, 6, 2, 15, 0.6, 0.2, 70, 0.3, 1.2, 4, 0, 0.15, 0.12, 2.5, 0.05, 20, 0.1, 60, 1.2, 20, 0.7, 120, 100, 4, 5])
    private static let apple = Food(name: "Äpple", group: .fruitBerries, per100: [
        52, 0.3, 11, 0.2, 0.03, 2.2, 0, 0, 0.01, 3, 0, 0.2, 2, 5, 0.02, 0.03, 0.1, 0.04, 3, 0, 5, 0.1, 5, 0.04, 110, 11, 0, 0])
    private static let chickpeaStew = Food(name: "Kikärtsgryta med grönsaker", group: .legumes, per100: [
        120, 5, 14, 4.5, 1.5, 4.5, 1, 0.8, 0.1, 80, 0, 1.5, 10, 8, 0.1, 0.05, 1, 0.15, 60, 0, 40, 1.8, 35, 0.9, 300, 100, 2, 5])

    private struct Plate {
        let title: String
        let items: [MealAnalysis.Item]
        var confidence = MealConfidence.high
        var notes = ""

        var analysis: MealAnalysis {
            MealAnalysis(isFood: true, title: title, confidence: confidence, items: items, notes: notes)
        }
    }

    private static let porridgeBreakfast = Plate(title: "Havregrynsgröt med blåbär och mjölk", items: [
        porridge.item(300, "1 stor tallrik, ca 3 dl"), milk.item(150, "1,5 dl"), blueberries.item(60, "1 dl")])
    private static let sandwichBreakfast = Plate(title: "Fullkornsmacka med ost, ägg och paprika", items: [
        bread.item(70, "2 skivor"), spread.item(8, "Tunt lager på båda"), cheese.item(20, "2 skivor"),
        pepper.item(40, "Några skivor"), egg.item(55, "1 ägg"), coffee.item(200, "1 kopp")], confidence: .medium)
    private static let juiceBreakfast = Plate(title: "Ostmacka och apelsinjuice", items: [
        bread.item(70, "2 skivor"), spread.item(10, "Lager på båda"), cheese.item(30, "3 skivor"),
        juice.item(250, "1 stort glas")], confidence: .medium)
    private static let yoghurtBreakfast = Plate(title: "Yoghurt med müsli och banan", items: [
        yoghurt.item(200, "2 dl"), muesli.item(45, "ca 1 dl"), banana.item(100, "1 banan")])
    private static let chickenLunch = Plate(title: "Kyckling med ris och sallad", items: [
        chicken.item(140, "1 filé, ca 140 g"), rice.item(200, "ca 3 dl"), salad.item(80, "1 näve"), oil.item(5, "Stekfett")])
    private static let soupLunch = Plate(title: "Linssoppa med fullkornsbröd", items: [
        lentilSoup.item(400, "1 djup tallrik, ca 4 dl"), bread.item(40, "1 skiva"), spread.item(5, "Tunt lager")])
    private static let pastaLunch = Plate(title: "Pasta bolognese", items: [
        pasta.item(250, "ca 4 dl"), bolognese.item(200, "ca 2 dl"), cheese.item(10, "Riven ost")], confidence: .medium,
        notes: "Mängden färs i såsen är svår att se.")
    private static let salmonDinner = Plate(title: "Ugnsbakad lax med potatis och broccoli", items: [
        salmon.item(140, "1 filé, ca 140 g"), potato.item(200, "4 små potatisar"), broccoli.item(100, "ca 2 dl"),
        oil.item(5, "Olja vid tillagning")])
    private static let meatballDinner = Plate(title: "Köttbullar med potatismos och lingon", items: [
        meatballs.item(150, "ca 10 köttbullar"), mash.item(200, "ca 2,5 dl"), creamSauce.item(70, "ca 0,7 dl"),
        lingon.item(30, "2 msk")], confidence: .medium, notes: "Såsens fetthalt är svår att bedöma.")
    private static let wineDinner = Plate(title: "Köttbullar med potatismos och ett glas vin", items: [
        meatballs.item(150, "ca 10 köttbullar"), mash.item(200, "ca 2,5 dl"), creamSauce.item(70, "ca 0,7 dl"),
        lingon.item(30, "2 msk"), wine.item(150, "1 glas, 15 cl")], confidence: .medium)
    private static let shrimpSandwich = Plate(title: "Räksmörgås med ägg", items: [
        bread.item(50, "1 tjock skiva"), shrimp.item(100, "ca 1,5 dl"), egg.item(30, "Ett halvt ägg"),
        salad.item(40, "Sallad och gurka"), mayonnaise.item(15, "1 msk")])
    private static let chickpeaDinner = Plate(title: "Kikärtsgryta med ris", items: [
        chickpeaStew.item(350, "ca 3,5 dl"), rice.item(150, "ca 2 dl")], confidence: .medium)
    private static let bunSnack = Plate(title: "Kanelbulle och kaffe", items: [
        bun.item(70, "1 bulle"), coffee.item(200, "1 kopp")])
    private static let appleSnack = Plate(title: "Äpple", items: [apple.item(150, "1 äpple")])
    private static let bananaSnack = Plate(title: "Banan", items: [banana.item(120, "1 stor banan")])
    private static let eveningSandwich = Plate(title: "Ostsmörgås och ett glas mjölk", items: [
        bread.item(40, "1 skiva"), spread.item(5, "Tunt lager"), cheese.item(20, "2 skivor"), milk.item(200, "1 glas")])

    /// Three weeks, today first: this week leans towards fish, soup and legumes, the weeks before towards meatballs,
    /// pasta and buns, so the comparison has something to show. Some dinners have a glass of wine, and the test
    /// profile's pulse and sleep show it the night after.
    private static let days: [[Plate?]] = [
        [porridgeBreakfast, soupLunch, appleSnack, salmonDinner, eveningSandwich],
        [yoghurtBreakfast, chickenLunch, bananaSnack, wineDinner, eveningSandwich],
        [sandwichBreakfast, pastaLunch, appleSnack, salmonDinner, eveningSandwich],
        [porridgeBreakfast, chickenLunch, nil, shrimpSandwich, eveningSandwich],
        [yoghurtBreakfast, soupLunch, appleSnack, chickpeaDinner, nil],
        [porridgeBreakfast, chickenLunch, bunSnack, salmonDinner, eveningSandwich],
        [sandwichBreakfast, soupLunch, appleSnack, chickpeaDinner, eveningSandwich],
        [juiceBreakfast, pastaLunch, bunSnack, meatballDinner, nil],
        [yoghurtBreakfast, chickenLunch, bunSnack, wineDinner, nil],
        [juiceBreakfast, pastaLunch, nil, shrimpSandwich, eveningSandwich],
        [porridgeBreakfast, pastaLunch, bunSnack, wineDinner, eveningSandwich],
        [juiceBreakfast, chickenLunch, bunSnack, meatballDinner, nil],
        [yoghurtBreakfast, pastaLunch, bunSnack, salmonDinner, nil],
        [juiceBreakfast, pastaLunch, nil, wineDinner, nil],
        [porridgeBreakfast, soupLunch, bunSnack, chickpeaDinner, eveningSandwich],
        [yoghurtBreakfast, chickenLunch, nil, wineDinner, eveningSandwich],
        [sandwichBreakfast, pastaLunch, appleSnack, meatballDinner, nil],
        [porridgeBreakfast, chickenLunch, bunSnack, salmonDinner, nil],
        [juiceBreakfast, soupLunch, appleSnack, wineDinner, eveningSandwich],
        [yoghurtBreakfast, pastaLunch, bananaSnack, meatballDinner, nil],
        [porridgeBreakfast, chickenLunch, bunSnack, shrimpSandwich, eveningSandwich],
        [sandwichBreakfast, pastaLunch, nil, wineDinner, nil]
    ]

    /// Whether the test profile had wine with dinner that many days ago.
    static func hadWine(daysAgo: Int) -> Bool {
        days.indices.contains(daysAgo) && days[daysAgo].contains { $0?.items.contains { $0.nutrients[.alcohol] > 0 } == true }
    }

    /// Breakfast, lunch, an afternoon snack, dinner and an evening sandwich, in minutes after midnight.
    private static let times = [460, 730, 920, 1110, 1270]

    static func meals(now: Date, calendar: Calendar = .current) -> [Meal] {
        let today = calendar.startOfDay(for: now)
        var meals: [Meal] = []
        for (back, plates) in days.enumerated() {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            for (slot, plate) in plates.enumerated() {
                guard let plate else { continue }
                let minutes = times[slot] + (back * 7) % 25
                guard let date = calendar.date(byAdding: .minute, value: minutes, to: day), date <= now else { continue }
                meals.append(plate.analysis.meal(at: date, hasPhoto: false))
            }
        }
        return meals.sorted { $0.date > $1.date }
    }

    /// The test profile's stand-in for the AI analysis: a plate that suits the time of day.
    static func analysis(at date: Date) -> MealAnalysis {
        switch MealOccasion(date: date) {
        case .breakfast: yoghurtBreakfast.analysis
        case .lunch: chickenLunch.analysis
        case .dinner: salmonDinner.analysis
        case .snack: shrimpSandwich.analysis
        }
    }
}
