import Foundation

// What Leme can see over time: the right days and months, averages without the day that is under way, and the meals.
// Run with the files listed for leme-timeline in scripts/run-tests.sh, with the path to gohealth-backend as argument.
@main
enum LemeTimelineTests {
    static var failures = 0

    static func check(_ condition: Bool, _ message: String) {
        if !condition { failures += 1; print("FAILED: \(message)") }
    }

    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }
        let now = at(2026, 12, 25, 18, 3), today = at(2026, 12, 25)
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today)! }
        let none = NutritionLog(meals: [], calendar: calendar)

        // Nothing measured, nothing said.
        let empty = LemeTimeline.history([:], meals: none, now: now, calendar: calendar)
        check(empty == LemeHistory(today: "2026-12-25", days: [], months: []), "nothing measured")

        // A year and a half of steps and sleep, with a workout every other day from November.
        var steps: [Date: Double] = [:], sleep: [Date: Double] = [:], training: [Date: Double] = [:]
        for day in 0..<550 { steps[back(day)] = day == 0 ? 100 : 8_000; sleep[back(day)] = day == 0 ? 300 : 420 }
        for day in stride(from: 1, to: 55, by: 2) { training[back(day)] = 30 }
        let long = LemeTimeline.history([.steps: steps, .sleep: sleep, .training: training], meals: none, now: now, calendar: calendar)
        check(long.days.count == 62 && long.days.first?.date == "2026-10-25" && long.days.last?.date == "2026-12-25", "two months of days, oldest first")
        check(Set(long.days.map(\.date)).count == 62, "no day twice where the clocks change")
        check(long.days.last?.values == ["steps": 100, "sleep_minutes": 300, "training_minutes": 0], "today so far, and a day of rest is zero")
        check(long.days.dropLast().last?.values["training_minutes"] == 30, "the workout on its day")
        check(long.months.map(\.month) == ["2025-12", "2026-01", "2026-02", "2026-03", "2026-04", "2026-05", "2026-06", "2026-07", "2026-08", "2026-09", "2026-10", "2026-11", "2026-12"],
              "this month and the twelve before")
        check(long.months.last?.days == 25 && long.months.last?.values["steps"] == 8_000, "today's steps do not lower the average")
        check(long.months.last?.values["sleep_minutes"] == 415, "the night that has passed counts: (24 × 420 + 300) / 25")
        check(long.months.last?.values["training_minutes"] == 12 * 30, "training is the month together")
        check(long.months.first?.days == 31 && long.months[10].days == 31, "whole months")

        // Faulty readings and days without a value.
        let gaps = LemeTimeline.history([.hrv: [back(3): 58.4, back(2): 0, back(1): .nan], .nightPulse: [back(1): 52]], meals: none, now: now, calendar: calendar)
        check(gaps.days == [.init(date: "2026-12-22", values: ["hrv": 58]), .init(date: "2026-12-24", values: ["night_pulse": 52])], "only what is measured")
        check(gaps.months == [.init(month: "2026-12", days: 2, values: ["hrv": 58, "night_pulse": 52])], "the days with a value are counted")
        let future = LemeTimeline.history([.steps: [back(-1): 5]], meals: none, now: now, calendar: calendar)
        check(future.days.isEmpty && future.months.isEmpty, "nothing from tomorrow")

        // Meals: per day, in the month and one by one.
        func meal(_ date: Date, _ title: String, kcal: Double, produce: Double = 0, more: [NutrientKind: Double] = [:]) -> Meal {
            let amounts = NutrientAmounts([.energy: kcal, .protein: 30, .fiber: 6].merging(more) { $1 })
            return Meal(date: date, title: title, items: [
                MealItem(name: "Rätt", portion: "", grams: 300, group: .other, nutrients: amounts),
                MealItem(name: "Grönt", portion: "", grams: produce, group: .vegetables, nutrients: .zero)], confidence: .medium)
        }
        let long60 = String(repeating: "å", count: 90)
        let meals = [meal(at(2026, 12, 24, 12, 5), "Lax", kcal: 600, produce: 200), meal(at(2026, 12, 24, 20, 30), "Pasta", kcal: 900, more: [.alcohol: 12]),
                     meal(at(2026, 12, 25, 9, 0), long60, kcal: 400, more: [.caffeine: 90]), meal(at(2026, 11, 2, 12, 0), "Soppa", kcal: 300)]
        let log = NutritionLog(meals: meals, calendar: calendar), reference = NutritionReference(sex: .male, age: 41)
        let eaten = LemeTimeline.history([:], meals: log, now: now, calendar: calendar)
        check(eaten.days.map(\.date) == ["2026-11-02", "2026-12-24", "2026-12-25"], "the days with photos")
        check(eaten.days[1].values == ["meals": 2, "energy_kcal": 1_500, "protein_g": 60, "fiber_g": 12, "produce_g": 200, "caffeine_mg": 0, "alcohol_g": 12], "a day's food")
        check(eaten.months.last?.values["energy_kcal"] == 1_500 && eaten.months.last?.values["meals"] == 3, "the food of the whole days, and every meal counted")

        let food = LemeTimeline.food(meals: log, reference: reference, nights: .empty, now: now, calendar: calendar)
        check(food.photoDays == 2 && food.nights == 0 && food.nightsNeeded == 14 && food.patterns.isEmpty, "two of the last seven days")
        check(food.meals.map(\.time) == ["2026-12-24T12:05", "2026-12-24T20:30", "2026-12-25T09:00"], "the meals of the last month, oldest first")
        check(food.meals[0].values == ["energy_kcal": 600, "protein_g": 30, "carbohydrate_g": 0, "fat_g": 0, "saturated_fat_g": 0, "fiber_g": 6, "free_sugar_g": 0, "produce_g": 200], "a meal")
        check(food.meals[1].values["alcohol_g"] == 12 && food.meals[2].values["caffeine_mg"] == 90 && food.meals[2].title.count == 60, "wine, coffee and a long name")
        check(food.intake["energy_kcal"] == Int((950 / reference.energyKcal * 100).rounded()) && food.intake["produce_g"] == 20, "per cent of the recommendation")
        check(food.score == NutritionScore.make(Array(meals.prefix(3)), reference: reference)?.total, "the same score as on Intag")
        let noFood = LemeTimeline.food(meals: none, reference: reference, nights: .empty, now: now, calendar: calendar)
        check(noFood.photoDays == 0 && noFood.meals.isEmpty && noFood.intake.isEmpty && noFood.score == nil, "no photos")
        let many = NutritionLog(meals: (0..<120).map { meal(back(0).addingTimeInterval(Double(-$0) * 6 * 3600), "\($0)", kcal: 500) }, calendar: calendar)
        let latest = LemeTimeline.food(meals: many, reference: reference, nights: .empty, now: now, calendar: calendar).meals
        check(latest.count == 40 && latest.last?.title == "0", "the latest forty")

        // The nights after: only what can be told, sleep in minutes.
        let patterns = [
            DietPattern(factor: .lateMeal, outcome: .pulse, with: [57, 58], without: [52, 53], chance: 0.01, strength: .clear),
            DietPattern(factor: .lowFibre, outcome: .sleep, with: [6.5], without: [7.25, 7.25], chance: 0.4, strength: .none),
            DietPattern(factor: .alcohol, outcome: .pulse, with: [], without: [52], chance: 1, strength: .waiting),
        ]
        let nights = LemeTimeline.food(meals: log, reference: reference, nights: MealNights(nights: [], patterns: patterns), now: now, calendar: calendar)
        check(nights.patterns == [.init(factor: "late_meal", outcome: "night_pulse", with: 58, without: 53, nightsWith: 2, nightsWithout: 2, strength: "clear"),
                                  .init(factor: "low_fibre", outcome: "sleep_minutes", with: 390, without: 435, nightsWith: 1, nightsWithout: 2, strength: "none")], "links between food and nights")

        // The server knows every name.
        let server = try String(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])
            .appendingPathComponent("supabase/functions/leme-chat/leme.ts"), encoding: .utf8)
        func table(_ name: String) -> String { server.components(separatedBy: "export const \(name)").dropFirst().first?.components(separatedBy: "\n};").first ?? "" }
        for kind in LemeTimeline.always + LemeTimeline.whenPresent { check(table("MEAL").contains("\(kind.rawValue): \""), "\(kind.rawValue) in a meal") }
        for factor in DietFactor.allCases { check(table("FACTORS").contains("\(LemeTimeline.name(factor)): \""), "\(factor) is known") }
        for strength in [DietPattern.Strength.none, .possible, .clear] {
            check(server.contains("\(LemeTimeline.name(strength) ?? "?"): \""), "\(strength) is known")
        }

        // A year of everything is quick to put together.
        var year: [LemeDaily: [Date: Double]] = [:]
        for measure in LemeDaily.allCases.prefix(10) { year[measure] = Dictionary(uniqueKeysWithValues: (0..<2_000).map { (back($0), 60) }) }
        let clock = ContinuousClock()
        let took = clock.measure { _ = LemeTimeline.history(year, meals: many, now: now, calendar: calendar) }

        print(failures == 0 ? "Leme over time ok: \(LemeDaily.allCases.count) columns, five years of days in \(took)" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
