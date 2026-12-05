import Foundation

// Run with swiftc -parse-as-library GoHealth/Nutrition.swift GoHealth/NutritionSamples.swift Tests/NutritionTests.swift -o /tmp/nutrition-tests

@main
enum NutritionTests {
    static var failures = 0

    static func check(_ condition: Bool, _ label: String) {
        if !condition { failures += 1; print("FAILED: \(label)") }
    }

    static func near(_ value: Double, _ expected: Double, _ tolerance: Double = 0.01) -> Bool {
        abs(value - expected) <= tolerance
    }

    @MainActor
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        // Saturday 5 December 2026.
        let now = at(5, 20)

        // The analyze-meal answer decodes with every nutrient, and unknown food groups and keys fall back safely.
        let answer = """
        {"is_food":true,"meal_title":"Laxfilé med potatis","confidence":"medium","notes":"",
         "items":[{"name":"Lax","portion":"1 filé","grams":140,"food_group":"fish_seafood",
                   "nutrients":{"energy_kcal":294,"protein_g":30.8,"vitamin_d_ug":9.8,"iodine_ug":21,"unknown_g":3}},
                  {"name":"Sås","portion":"2 msk","grams":30,"food_group":"gravy",
                   "nutrients":{"energy_kcal":36,"salt_g":0.3}}]}
        """
        let analysis = try MealAnalysis.decode(Data(answer.utf8))
        check(analysis.isFood && analysis.title == "Laxfilé med potatis" && analysis.confidence == .medium, "decodes the meal")
        check(analysis.items.count == 2 && analysis.items[0].group == .fishSeafood, "decodes the items")
        check(analysis.items[1].group == .other, "an unknown food group becomes other")
        check(near(analysis.items[0].nutrients[.vitaminD], 9.8), "nutrients map by key")
        check(analysis.items[0].nutrients[.calcium] == 0, "a nutrient not given counts as nothing")

        // A saved meal adds up the items as the patient adjusted them, and round-trips through JSON.
        var meal = analysis.meal(at: at(5, 18), hasPhoto: true)
        meal.items[0].scale = 0.5
        check(near(meal.totals[.energy], 147 + 36), "the totals follow the adjusted portions")
        check(near(meal.items[0].eatenGrams, 70), "the eaten weight follows the adjustment")
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        let stored = try decoder.decode(Meal.self, from: encoder.encode(meal))
        check(stored == meal, "a meal round-trips through JSON")
        check(meal.occasion == .dinner, "18:00 is dinner")
        check(MealOccasion(date: at(5, 7, 30)) == .breakfast && MealOccasion(date: at(5, 12)) == .lunch
              && MealOccasion(date: at(5, 15)) == .snack, "the meal follows the time of day")
        check(meal.plate[.protein] != nil && meal.plate[.vegetables] == nil, "the plate counts its parts")

        // Reference values: NNR 2023 as Livsmedelsverket gives them.
        let woman = NutritionReference(sex: .female, age: 40)
        let man = NutritionReference(sex: .male, age: 40)
        let older = NutritionReference(sex: .female, age: 80)
        check(near(woman.energyKcal, 2151), "a woman of 25–50 has about 2 150 kcal at medium activity")
        check(woman.goal(.iron) == .atLeast(15) && man.goal(.iron) == .atLeast(9), "iron by sex")
        check(NutritionReference(sex: .female, age: 60).goal(.iron) == .atLeast(8), "less iron after 50")
        check(woman.goal(.vitaminD) == .atLeast(10) && older.goal(.vitaminD) == .atLeast(20), "more vitamin D from 75")
        check(woman.goal(.calcium) == .atLeast(950) && NutritionReference(sex: .male, age: 20).goal(.calcium) == .atLeast(1000),
              "calcium by age")
        check(woman.goal(.salt) == .atMost(5.75) && woman.goal(.salt).isLimit, "salt is a ceiling")
        check(woman.goal(.fiber) == .atLeast(25) && man.goal(.fiber) == .atLeast(35), "fibre by sex")
        check(NutritionReference(sex: .unspecified, age: nil).goal(.fiber) == .atLeast(30), "without a sex, the average")
        check(NutritionReference(sex: .female, age: nil).age == 35, "without an age, 25–50")
        check(woman.goal(.salt).label(.salt) == "högst 5,75 g", "the salt label")
        check(woman.goal(.vitaminD).label(.vitaminD) == "minst 10 µg", "a recommended intake's label")

        // The example weeks: this week is better than the week before.
        let samples = NutritionSamples.meals(now: now, calendar: calendar)
        check(samples.allSatisfy { $0.date <= now }, "no example meal after now")
        let log = NutritionLog(meals: samples, calendar: calendar)
        let thisWeek = log.thisWeek(now: now), lastWeek = log.lastWeek(now: now)
        check(calendar.component(.weekday, from: thisWeek.start) == 2, "weeks start on Monday")
        check(log.loggedDays(in: thisWeek) == 6 && log.loggedDays(in: lastWeek) == 7, "Monday to Saturday, and all last week")
        let thisAverage = log.averageDay(in: thisWeek)!, lastAverage = log.averageDay(in: lastWeek)!
        check(thisAverage[.vitaminD] > lastAverage[.vitaminD], "more vitamin D this week")
        check(thisAverage[.freeSugar] < lastAverage[.freeSugar], "less free sugar this week")
        check(log.averageProduce(in: thisWeek)! > log.averageProduce(in: lastWeek)!, "more produce this week")
        check(log.weekDays(startingAt: thisWeek.start).count == 7, "a week has seven days")
        check(log.days().first?.meals.first?.occasion == .breakfast, "days run from breakfast")

        // The diet score.
        let thisScore = NutritionScore.make(log.meals(in: thisWeek), reference: woman)!
        let lastScore = NutritionScore.make(log.meals(in: lastWeek), reference: woman)!
        check(thisScore.total > lastScore.total, "the better week scores higher (\(thisScore.total) against \(lastScore.total))")
        check((0...100).contains(thisScore.total) && thisScore.factors.count == 4, "a score with its four factors")
        check(thisScore.factors.allSatisfy { (0...1).contains($0.share) }, "every share between 0 and 1")
        check(NutritionScore.make([meal], reference: woman) == nil, "one meal is too little to score")

        // Density: the same meals twice over score the same, so a meal not photographed does not lower the score.
        let doubled = log.meals(in: thisWeek).flatMap { [$0, $0] }
        check(NutritionScore.make(doubled, reference: woman)?.total == thisScore.total, "the score is per energy")

        let snapshot = NutritionGradeSnapshot.make(log, reference: woman, now: now)
        check(snapshot != nil && snapshot!.trend.count >= 6, "Hälsobetyg gets a score and a trend")

        // The store keeps the test profile's meals in memory.
        let store = MealStore(accountID: UUID(), isBeta: true, now: now)
        let before = store.meals.count
        try store.save(meal, photo: Data([1, 2, 3]))
        check(store.meals.count == before + 1 && store.photo(for: meal) == Data([1, 2, 3]), "saves with its photo")
        var renamed = meal
        renamed.title = "Lax"
        try store.save(renamed)
        check(store.meals.count == before + 1 && store.meals.contains { $0.title == "Lax" }, "saving again replaces")
        try store.remove(renamed)
        check(store.meals.count == before && store.photo(for: meal) == nil, "removes the meal and its photo")

        // The function's statuses.
        check(MealAnalysisError(status: 429) == .quotaExceeded && MealAnalysisError(status: 404) == .unavailable, "statuses")

        print(failures == 0 ? "All nutrition tests passed" : "\(failures) failed")
        if failures > 0 { exit(1) }
    }
}
