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
        check(MealAnalysisError(status: 504) == .tooSlow && MealAnalysisError(status: 503) == .busy && MealAnalysisError(status: 502) == .unavailable,
              "too slow, busy and failed are told apart")
        check(MealAnalysisError(status: 401) == .signedOut && MealAnalysisError(status: 400) == .rejectedImage
              && MealAnalysisError(status: 413) == .rejectedImage && MealAnalysisError(status: 422) == .declined, "and what the patient can do something about")
        check(MealAnalysisError(URLError(.timedOut)) == .tooSlow && MealAnalysisError(URLError(.notConnectedToInternet)) == .offline
              && MealAnalysisError(URLError(.userAuthenticationRequired)) == .signedOut && MealAnalysisError(MealAnalysisError.busy) == .busy, "errors on the phone")
        check(MealAnalysisError(CancellationError()) == nil && MealAnalysisError(URLError(.cancelled)) == nil, "calling it off is no error")
        check(MealAnalysisError(CocoaError(.fileReadUnknown)) == .unavailable, "anything else")
        let every: [MealAnalysisError] = [.notFood(""), .quotaExceeded, .declined, .busy, .tooSlow, .rejectedImage, .missingPhoto, .signedOut, .offline, .unavailable]
        check(every.allSatisfy { $0.errorDescription?.isEmpty == false }, "every error says something")
        check(every.filter(\.describingHelps) == [.notFood("")] && !MealAnalysisError.quotaExceeded.isWorthRetrying && MealAnalysisError.tooSlow.isWorthRetrying,
              "words help when the photo shows no food, and waiting when it was slow")

        // Alcohol and caffeine: read from the answer, kept with the meal, and no part of the score or the wheel.
        let wine = try MealAnalysis.decode(Data(#"""
        {"is_food":true,"meal_title":"Vin","confidence":"high","notes":"","items":[{"name":"Rödvin","portion":"1 glas","grams":150,"food_group":"drinks",
         "nutrients":{"energy_kcal":125,"alcohol_g":15,"caffeine_mg":2}}]}
        """#.utf8))
        check(wine.items[0].nutrients[.alcohol] == 15 && wine.items[0].nutrients[.caffeine] == 2, "alcohol and caffeine are read")
        let kept = try JSONDecoder().decode(NutrientAmounts.self, from: JSONEncoder().encode(wine.items[0].nutrients))
        check(kept[.alcohol] == 15, "and kept")
        check(!NutrientKind.essentials.contains(.alcohol) && !NutrientKind.limits.contains(.alcohol)
              && !NutrientKind.essentials.contains(.caffeine) && !NutrientKind.limits.contains(.caffeine), "outside the wheel, the limits and the score")

        // When the photo was taken.
        let stockholm = calendar.timeZone
        func taken(_ text: String?, _ offset: String? = nil) -> Date? { MealPhotoTime.parse(text, offset: offset, now: now, timeZone: stockholm) }
        check(taken("2026:12:04 18:32:10") == at(4, 18, 32).addingTimeInterval(10), "the camera's own time")
        check(taken("2026:12:04 18:32:10", "+01:00") == taken("2026:12:04 18:32:10"), "with its offset")
        check(taken("2026:12:04 18:32:10", "+00:00") == at(4, 19, 32).addingTimeInterval(10), "taken in London")
        check(taken("2026:12:04 18:32:10", "nonsense") == taken("2026:12:04 18:32:10"), "an odd offset is left out")
        check(taken(nil) == nil && taken("") == nil && taken("0000:00:00 00:00:00") == nil, "no time")
        check(taken("2027:01:01 12:00:00") == nil && taken("2019:01:01 12:00:00") == nil, "a camera that was never set")

        print(failures == 0 ? "All nutrition tests passed" : "\(failures) failed")
        if failures > 0 { exit(1) }
    }
}
