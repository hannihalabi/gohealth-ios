import Foundation

// Run with swiftc -parse-as-library GoHealth/Nutrition.swift GoHealth/NutritionSamples.swift GoHealth/PulseMinutes.swift \
//   GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/RestingPulse.swift GoHealth/MealNights.swift \
//   Tests/MealNightsTests.swift -o /tmp/meal-nights-tests

@main
enum MealNightsTests {
    static var failures = 0

    static func check(_ condition: Bool, _ label: String) {
        if !condition { failures += 1; print("FAILED: \(label)") }
    }

    static func near(_ value: Double?, _ expected: Double, _ tolerance: Double = 0.01) -> Bool {
        value.map { abs($0 - expected) <= tolerance } ?? false
    }

    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
        }
        func meal(_ date: Date, _ amounts: [NutrientKind: Double]) -> Meal {
            Meal(date: date, title: "Mat", items: [MealItem(name: "Mat", portion: "", grams: 300, group: .other, nutrients: NutrientAmounts(amounts))],
                 confidence: .high)
        }
        let plain: [NutrientKind: Double] = [.energy: 600, .protein: 25, .carbohydrate: 75, .fat: 20, .fiber: 12]
        func with(_ extra: [NutrientKind: Double]) -> [NutrientKind: Double] { plain.merging(extra) { $1 } }
        /// 23:00 until seven in the morning of `day`, `hours` of it asleep.
        func night(_ day: Int, hours: Double = 8) -> SleepNight {
            SleepNight(wakeDay: at(day, 0), segments: [SleepSegment(start: at(day - 1, 23), end: at(day - 1, 23).addingTimeInterval(hours * 3600), stage: .light)], source: "Test")
        }
        let adult = NutritionReference(sex: .female, age: 40)
        func make(_ meals: [Meal], _ nights: [SleepNight], _ pulse: [Date: Double] = [:]) -> MealNights {
            MealNights.make(meals: meals, nights: nights, pulse: pulse, reference: adult, calendar: calendar)
        }

        // ---- What a day had ----
        let bedtime = at(3, 23)
        func has(_ factor: DietFactor, _ meals: Meal...) -> Bool { DietFactor.present(in: meals, bedtime: bedtime, reference: adult).contains(factor) }
        check(has(.lateMeal, meal(at(3, 20), plain)) && !has(.lateMeal, meal(at(3, 19, 59), plain)), "a meal within three hours is late")
        check(!has(.lateMeal, meal(at(3, 22), [.energy: 60])), "a cup of milk is not a meal")
        check(has(.alcohol, meal(at(3, 18), with([.alcohol: 15]))) && !has(.alcohol, meal(at(3, 18), with([.alcohol: 2]))), "a glass of wine, not a drop")
        check(has(.caffeine, meal(at(3, 14), [.energy: 5, .caffeine: 90])) && !has(.caffeine, meal(at(3, 13, 59), [.energy: 5, .caffeine: 90])), "coffee within nine hours")
        check(has(.caffeine, meal(at(3, 15), [.caffeine: 45]), meal(at(3, 19), [.caffeine: 45])), "two small cups add up")
        check(has(.sugar, meal(at(3, 12), with([.freeSugar: 16]))) && !has(.sugar, meal(at(3, 12), with([.freeSugar: 14]))), "a tenth of the energy from sugar")
        check(has(.saturatedFat, meal(at(3, 12), with([.saturatedFat: 7]))) && !has(.saturatedFat, meal(at(3, 12), with([.saturatedFat: 6]))), "and from saturated fat")
        check(has(.lowFibre, meal(at(3, 12), with([.fiber: 6]))) && !has(.lowFibre, meal(at(3, 12), plain)), "25 g in 2 150 kcal")

        // ---- The day before a night ----
        let two = make([meal(at(2, 21), plain), meal(at(3, 8), plain), meal(at(3, 18), plain), meal(at(4, 0, 30), plain), meal(at(4, 8), plain)],
                       [night(3), night(4)], [at(4, 0): 55])
        check(two.nights.map(\.wakeDay) == [at(4, 0), at(3, 0)], "newest first")
        check(two.nights[0].meals.map(\.date) == [at(3, 8), at(3, 18)], "from waking to falling asleep: not last night's, not this morning's")
        check(two.nights[0].isWhole && !two.nights[1].isWhole, "one meal is not a day to compare")
        check(two.nights[0].pulse == 55 && two.nights[1].pulse == nil && two.nights[0].hours == 8, "with its own night")
        check(two.whole == 1 && !two.isEnough && two.found.isEmpty, "one night says nothing")
        check(make([], [night(3)]) == .empty && make([meal(at(3, 12), plain)], []).nights.isEmpty, "nothing without both")
        check(make([meal(at(2, 12), plain), meal(at(2, 18), plain)], [night(3, hours: 2)]).nights.isEmpty, "two hours is no night")
        // The night between was not recorded: only the last eighteen hours are that day's.
        let gap = make([meal(at(3, 21), plain), meal(at(4, 12), plain), meal(at(4, 18), plain)], [night(3), night(5)])
        check(gap.nights.map { $0.meals.count } == [2], "a day whose night is missing is left out: \(gap.nights.map { $0.meals.count })")

        // ---- Patterns ----
        // Twenty days, every other with wine: the pulse is five beats higher and the sleep an hour shorter after it.
        let wobble = [0.0, 1.2, -0.8, 0.5, -1.1, 0.9, -0.4, 1.0, -0.6, 0.3]
        func month(pulse effect: Double, sleep hours: Double, days: Int = 20) -> MealNights {
            var meals: [Meal] = [], nights = [night(1)], pulse: [Date: Double] = [:]
            for day in 1...days {
                let wine = day % 2 == 0
                // The same spread on both sides.
                let noise = wobble[(day / 2) % 10]
                meals += [meal(at(day, 12), plain), meal(at(day, 18), wine ? with([.alcohol: 15]) : plain)]
                nights.append(night(day + 1, hours: 7.5 + noise * 0.2 - (wine ? hours : 0)))
                pulse[at(day + 1, 0)] = 54 + noise + (wine ? effect : 0)
            }
            return make(meals, nights, pulse)
        }
        let wine = month(pulse: 5, sleep: 1)
        check(wine.whole == 20 && wine.isEnough, "twenty nights")
        let higher = wine.pattern(.alcohol, .pulse)!, shorter = wine.pattern(.alcohol, .sleep)!
        check(higher.strength == .clear && near(higher.difference, 5, 0.6), "a higher pulse after wine: \(higher.difference ?? 0), \(higher.chance)")
        check(shorter.strength == .clear && near(shorter.difference, -1, 0.2), "and a shorter night")
        check(NightOutcome.pulse.isWorse(higher.difference!) && NightOutcome.sleep.isWorse(shorter.difference!), "both for the worse")
        check(wine.found.count == 2 && wine.found.allSatisfy { $0.factor == .alcohol }, "and nothing else is found")
        check(wine.pattern(.lateMeal, .pulse)?.strength == .waiting, "without a late meal there is nothing to compare")
        check(higher.text == "Efter dagar med alkohol var nattpulsen i snitt 59 slag/min, mot 54 slag/min utan.", higher.text ?? "no text")
        check(near(wine.nights[0].usualPulse, 56.5, 0.8) && near(wine.nights[0].usualHours, 7, 0.4), "the person's own normal")

        let nothing = month(pulse: 0, sleep: 0)
        check(nothing.found.isEmpty && nothing.pattern(.alcohol, .pulse)?.strength == DietPattern.Strength.none, "no difference, no pattern")
        check(month(pulse: 0.8, sleep: 0.1).found.isEmpty, "less than a beat or a quarter of an hour is not worth mentioning")
        check(month(pulse: 5, sleep: 1, days: 8).found.isEmpty, "eight nights are too few, however large the difference")

        // Food without any effect: chance alone must almost never be called clear, in 400 made-up people.
        var seed: UInt64 = 42
        func random() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 33) / Double(1 << 31)
        }
        func normal() -> Double { (0..<12).reduce(0) { sum, _ in sum + random() } - 6 }
        var clear = 0, possible = 0
        for _ in 0..<400 {
            let nights = (0..<40).map { number in
                MealNight(wakeDay: at(1, 0).addingTimeInterval(Double(number) * 86_400), bedtime: at(1, 0), meals: [], isWhole: true,
                          factors: Set(DietFactor.allCases.filter { _ in random() < 0.4 }), hours: 7 + normal() * 0.8, pulse: 55 + normal() * 3,
                          usualHours: nil, usualPulse: nil)
            }
            let patterns = MealNights.patterns(nights)
            if patterns.contains(where: { $0.strength == .clear }) { clear += 1 }
            possible += patterns.filter { $0.strength == .possible }.count
        }
        check(clear <= 32, "at most about one in twenty is told of a clear pattern that is not there: \(clear) of 400")
        check(Double(possible) / (400 * 14) < 0.06, "a possible one is one comparison in twenty: \(possible) of 5600")

        // Welch's test against values from the t distribution's table.
        check(near(MealNights.incompleteBeta(10 / (10 + 2.228 * 2.228), 5, 0.5), 0.05, 0.0002), "t 2,228 with 10 degrees is 5 %")
        check(near(MealNights.incompleteBeta(30 / (30 + 2.750 * 2.750), 15, 0.5), 0.01, 0.0001), "t 2,750 with 30 degrees is 1 %")
        check(near(MealNights.incompleteBeta(4 / 4.0001, 2, 0.5), 1, 0.01) && MealNights.incompleteBeta(0, 2, 0.5) == 0, "from none to all")
        check(MealNights.chance([5, 5, 5], [6, 6, 6]) == 1, "values without spread prove nothing")

        // ---- In words ----
        check(NightOutcome.pulse.change(4.4) == "+4 slag/min" && NightOutcome.pulse.change(-0.3) == "±0", "a change in pulse")
        check(NightOutcome.sleep.change(-0.8) == "−48 min" && NightOutcome.sleep.change(1.25) == "+1 t 15 min", "a change in sleep")

        // The example weeks have something to show.
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 20))!
        let samples = NutritionSamples.meals(now: now, calendar: calendar)
        check(Set(samples.map { calendar.startOfDay(for: $0.date) }).count >= 20, "three weeks of example meals")
        check(samples.contains { $0.totals[.alcohol] > 0 } && samples.contains { $0.totals[.caffeine] > 0 }, "with wine and coffee in them")

        if failures > 0 { print("\(failures) failed"); exit(1) }
        print("Meal and night tests passed: seven factors, two outcomes, no pattern without enough nights or by chance (\(clear) of 400).")
    }
}
