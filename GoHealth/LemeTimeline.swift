import Foundation

/**
 What Leme can see over time, worked out on the phone: the last two months day by day, this month and the twelve before as
 averages, and the photographed meals. The averages are made here, so that Leme does not have to add up sixty rows.
 Foundation only, so the tests can run it with swiftc.
 */
enum LemeTimeline {
    /// `measured` has one value per day or night, keyed by any time of its day; a night belongs to the morning it ended.
    static func history(_ measured: [LemeDaily: [Date: Double]], meals log: NutritionLog, now: Date, calendar: Calendar) -> LemeHistory {
        var byDay: [Date: [LemeDaily: Double]] = [:]
        for (measure, days) in measured {
            for (date, value) in days where value.isFinite && measure.range.contains(value) {
                byDay[calendar.startOfDay(for: date), default: [:]][measure] = value
            }
        }
        // A day with other values and no training is a day of rest, not a day without a value.
        if measured[.training]?.isEmpty == false {
            for day in byDay.keys where byDay[day]?[.training] == nil { byDay[day]?[.training] = 0 }
        }
        for (day, meals) in log.days() {
            let total = NutritionLog.total(meals)
            byDay[day, default: [:]].merge([
                .meals: Double(meals.count), .energy: total[.energy], .protein: total[.protein], .fiber: total[.fiber],
                .produce: meals.reduce(0) { $0 + $1.produceGrams }, .caffeine: total[.caffeine], .alcohol: total[.alcohol],
            ]) { $1 }
        }

        let today = calendar.startOfDay(for: now), format = Format(calendar)
        byDay = byDay.filter { $0.key <= today && !$0.value.isEmpty }
        let first = calendar.date(byAdding: .day, value: 1 - LemeHistory.dayCount, to: today) ?? today
        let days = byDay.keys.filter { $0 >= first }.sorted().map { LemeHistory.Day(date: format.day($0), values: LemeDaily.payload(byDay[$0] ?? [:])) }

        let thisMonth = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let months = (0..<LemeHistory.monthCount).reversed().compactMap { back -> LemeHistory.Month? in
            guard let start = calendar.date(byAdding: .month, value: -back, to: thisMonth),
                  let end = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
            let inMonth = byDay.filter { $0.key >= start && $0.key < end }
            guard !inMonth.isEmpty else { return nil }
            var values: [LemeDaily: Double] = [:]
            for measure in LemeDaily.allCases {
                // Today is still going on, so it only counts for what is done: the night, and the sums.
                let found = inMonth.compactMap { day, all in day < today || measure.isNight || measure.isSummed ? all[measure] : nil }
                guard !found.isEmpty else { continue }
                let sum = found.reduce(0, +)
                values[measure] = measure.isSummed ? sum : sum / Double(found.count)
            }
            return LemeHistory.Month(month: format.month(start), days: inMonth.count, values: LemeDaily.payload(values))
        }
        return LemeHistory(today: format.day(today), days: days, months: months)
    }

    static func food(meals log: NutritionLog, reference: NutritionReference, nights: MealNights, now: Date, calendar: Calendar) -> LemeFood {
        let week = log.lastSevenDays(now: now), format = Format(calendar)
        var intake: [String: Int] = [:]
        if let day = log.averageDay(in: week) {
            for kind in NutrientKind.allCases { intake[kind.rawValue] = percent(reference.goal(kind).ratio(day[kind])) }
            intake["produce_g"] = percent((log.averageProduce(in: week) ?? 0) / NutritionReference.produceGrams)
        }
        let oldest = calendar.date(byAdding: .day, value: -31, to: week.end) ?? week.start
        let latest = log.meals.filter { $0.date >= oldest && $0.date < week.end }.prefix(LemeFood.mealCount).reversed()
        return LemeFood(
            photoDays: log.loggedDays(in: week),
            score: NutritionScore.make(log.meals(in: week), reference: reference)?.total,
            intake: intake,
            meals: latest.map { meal in
                let total = meal.totals
                var values = Dictionary(uniqueKeysWithValues: always.map { ($0.rawValue, Int(total[$0].rounded())) })
                for kind in whenPresent where total[kind].rounded() > 0 { values[kind.rawValue] = Int(total[kind].rounded()) }
                values["produce_g"] = Int(meal.produceGrams.rounded())
                return .init(time: format.minute(meal.date), title: String(meal.title.prefix(LemeFood.titleLength)), values: values)
            },
            nights: nights.whole, nightsNeeded: MealNights.leastNights,
            patterns: nights.patterns.compactMap(pattern)
        )
    }

    /// What every meal is told with, and what only some meals hold.
    static let always: [NutrientKind] = [.energy, .protein, .carbohydrate, .fat, .saturatedFat, .fiber, .freeSugar]
    static let whenPresent: [NutrientKind] = [.caffeine, .alcohol]

    private static func percent(_ ratio: Double) -> Int { Int((min(max(ratio, 0), 1_000) * 100).rounded()) }

    private static func pattern(_ found: DietPattern) -> LemeFood.Pattern? {
        guard let strength = name(found.strength), let with = found.meanWith, let without = found.meanWithout else { return nil }
        let scale: Double = found.outcome == .sleep ? 60 : 1
        return .init(factor: name(found.factor), outcome: found.outcome == .sleep ? "sleep_minutes" : "night_pulse",
                     with: Int((with * scale).rounded()), without: Int((without * scale).rounded()),
                     nightsWith: found.with.count, nightsWithout: found.without.count, strength: strength)
    }

    /// The server's names.
    static func name(_ factor: DietFactor) -> String {
        switch factor {
        case .lateMeal: "late_meal"
        case .alcohol: "alcohol"
        case .caffeine: "caffeine"
        case .weakDiet: "weak_diet"
        case .sugar: "sugar"
        case .saturatedFat: "saturated_fat"
        case .lowFibre: "low_fibre"
        }
    }

    /// Nil while there are too few nights to say anything.
    static func name(_ strength: DietPattern.Strength) -> String? {
        switch strength {
        case .waiting: nil
        case .none: "none"
        case .possible: "possible"
        case .clear: "clear"
        }
    }

    /// Dates as the server reads them, whatever calendar and language the phone has.
    private struct Format {
        let calendar: Calendar

        init(_ calendar: Calendar) {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = calendar.timeZone
            self.calendar = gregorian
        }

        private func text(_ date: Date) -> String {
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            func two(_ value: Int?) -> String { (value ?? 0) < 10 ? "0\(value ?? 0)" : "\(value ?? 0)" }
            return "\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day))T\(two(parts.hour)):\(two(parts.minute))"
        }

        func month(_ date: Date) -> String { String(text(date).prefix(7)) }
        func day(_ date: Date) -> String { String(text(date).prefix(10)) }
        func minute(_ date: Date) -> String { text(date) }
    }
}
