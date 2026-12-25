import Foundation

/**
 Kost och natt: whether what was eaten shows in the night after. Each day's photographed meals are put beside the night
 that followed, how long it was slept and Nattpuls, the pulse asleep. For each thing in the food that studies have tied to
 sleep or the night's pulse, the nights after a day with it are compared with the nights after a day without. A difference
 is only called a pattern when chance alone would rarely make it, and never a cause: weekends, stress and training follow
 food around. All of it is worked out on the phone. Foundation only, so the tests can run it with swiftc.
 */
enum DietFactor: String, CaseIterable, Identifiable {
    case lateMeal, alcohol, caffeine, weakDiet, sugar, saturatedFat, lowFibre

    var id: Self { self }

    static let lateHours = 3.0, lateKcal = 150.0
    static let alcoholGrams = 8.0
    static let caffeineHours = 9.0, caffeineMilligrams = 80.0
    static let goodDiet = 70

    var title: String {
        switch self {
        case .lateMeal: "Sen måltid"
        case .alcohol: "Alkohol"
        case .caffeine: "Sent koffein"
        case .weakDiet: "Lågt kostbetyg"
        case .sugar: "Mycket socker"
        case .saturatedFat: "Mycket mättat fett"
        case .lowFibre: "Lite fiber"
        }
    }

    /// In "efter dagar med …".
    var inText: String {
        switch self {
        case .lateMeal: "en sen måltid"
        case .alcohol: "alkohol"
        case .caffeine: "sent koffein"
        case .weakDiet: "lågt kostbetyg"
        case .sugar: "mycket socker"
        case .saturatedFat: "mycket mättat fett"
        case .lowFibre: "lite fiber"
        }
    }

    /// When a day counts as one with it.
    var rule: String {
        switch self {
        case .lateMeal: "Minst 150 kcal inom 3 timmar innan du somnade"
        case .alcohol: "Minst 8 gram, ungefär ett litet glas vin"
        case .caffeine: "Minst 80 mg, ungefär en kopp kaffe, inom 9 timmar innan du somnade"
        case .weakDiet: "Dagens kostbetyg under 70"
        case .sugar: "Över 10 % av dagens energi från fritt socker"
        case .saturatedFat: "Över 10 % av dagens energi från mättat fett"
        case .lowFibre: "Mindre fiber än rekommenderat för dagens energi"
        }
    }

    var symbol: String {
        switch self {
        case .lateMeal: "clock"
        case .alcohol: "wineglass"
        case .caffeine: "cup.and.saucer"
        case .weakDiet: "leaf"
        case .sugar: "cube"
        case .saturatedFat: "drop"
        case .lowFibre: "circle.grid.cross"
        }
    }

    /// What a day's meals had, before a night that began at `bedtime`.
    static func present(in meals: [Meal], bedtime: Date, reference: NutritionReference) -> Set<DietFactor> {
        let eaten = meals.map { (hours: bedtime.timeIntervalSince($0.date) / 3600, total: $0.totals) }
        func sum(_ kind: NutrientKind, within hours: Double = .infinity) -> Double {
            eaten.reduce(0) { $0 + ($1.hours <= hours ? $1.total[kind] : 0) }
        }
        let energy = max(sum(.energy), 1)
        return Set(allCases.filter { factor in
            switch factor {
            case .lateMeal: eaten.contains { $0.hours <= lateHours && $0.total[.energy] >= lateKcal }
            case .alcohol: sum(.alcohol) >= alcoholGrams
            case .caffeine: sum(.caffeine, within: caffeineHours) >= caffeineMilligrams
            case .weakDiet: (NutritionScore.make(meals, reference: reference)?.total ?? 100) < goodDiet
            case .sugar: sum(.freeSugar) * 4 / energy > 0.10
            case .saturatedFat: sum(.saturatedFat) * 9 / energy > 0.10
            case .lowFibre: sum(.fiber) / energy < reference.goal(.fiber).amount / reference.energyKcal
            }
        })
    }
}

/// What a night is judged by.
enum NightOutcome: String, CaseIterable, Identifiable {
    case pulse, sleep

    var id: Self { self }
    var title: String { self == .pulse ? "Nattpuls" : "Sömn" }
    /// The least difference worth mentioning: a beat a minute, a quarter of an hour.
    var least: Double { self == .pulse ? 1 : 0.25 }

    /// "54 slag/min" or "6 t 48 min".
    func format(_ value: Double) -> String {
        self == .pulse ? "\(Int(value.rounded())) slag/min" : SleepNights.duration(value * 3600)
    }

    /// "+4 slag/min" or "−32 min"; "±0" when it rounds away.
    func change(_ value: Double) -> String {
        let amount = self == .pulse ? value : value * 60
        let whole = Int(abs(amount).rounded())
        guard whole > 0 else { return "±0" }
        let text = self == .pulse ? "\(whole) slag/min" : SleepNights.duration(abs(value) * 3600)
        return (amount > 0 ? "+" : "−") + text
    }

    /// Whether a change in this direction is the unwanted one: a higher pulse, a shorter sleep.
    func isWorse(_ change: Double) -> Bool { self == .pulse ? change > 0 : change < 0 }
}

/// A night with the meals of the day before it.
struct MealNight: Identifiable, Equatable {
    /// The morning it ended.
    let wakeDay: Date
    let bedtime: Date
    /// From waking the day before until falling asleep, oldest first.
    let meals: [Meal]
    /// Whether the day has enough meals to be compared: two, with 500 kcal together.
    let isWhole: Bool
    let factors: Set<DietFactor>
    let hours: Double
    let pulse: Double?
    /// The person's own normal, from up to thirty nights before.
    let usualHours: Double?
    let usualPulse: Double?

    var id: Date { wakeDay }

    func value(_ outcome: NightOutcome) -> Double? { outcome == .pulse ? pulse : hours }
    func usual(_ outcome: NightOutcome) -> Double? { outcome == .pulse ? usualPulse : usualHours }
}

/// The nights after days with something in the food against the nights after days without it.
struct DietPattern: Identifiable, Equatable {
    enum Strength: Int, Comparable {
        /// Too few nights on one side.
        case waiting
        /// Enough nights, and no difference that chance would not make.
        case none
        /// Chance alone would make it less than once in twenty.
        case possible
        /// The same, counting that many things are compared at once.
        case clear

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let factor: DietFactor
    let outcome: NightOutcome
    let with: [Double]
    let without: [Double]
    /// How often chance alone would make a difference at least this large.
    let chance: Double
    var strength: Strength

    var id: String { "\(factor.rawValue) \(outcome.rawValue)" }
    var meanWith: Double? { MealNights.mean(with) }
    var meanWithout: Double? { MealNights.mean(without) }
    var difference: Double? { meanWith.flatMap { a in meanWithout.map { a - $0 } } }

    /// "Efter dagar med alkohol var nattpulsen i snitt 58 slag/min, mot 53 slag/min utan."
    var text: String? {
        guard let a = meanWith, let b = meanWithout else { return nil }
        return "Efter dagar med \(factor.inText) var \(outcome == .pulse ? "nattpulsen" : "sömnen") i snitt \(outcome.format(a)), mot \(outcome.format(b)) utan."
    }
}

struct MealNights: Equatable {
    /// The nights that follow a day with a photographed meal, newest first.
    let nights: [MealNight]
    /// Every factor against every outcome, in order.
    let patterns: [DietPattern]

    static let empty = MealNights(nights: [], patterns: [])

    /// The nights that can be compared before anything is said, and on each side of a comparison.
    static let leastNights = 14, leastEach = 5

    var whole: Int { nights.filter(\.isWhole).count }
    var isEnough: Bool { whole >= Self.leastNights }

    /// The patterns that hold, the surest first.
    var found: [DietPattern] {
        patterns.filter { $0.strength >= .possible }.sorted { ($0.strength, $1.chance) > ($1.strength, $0.chance) }
    }

    func pattern(_ factor: DietFactor, _ outcome: NightOutcome) -> DietPattern? {
        patterns.first { $0.factor == factor && $0.outcome == outcome }
    }

    static func make(meals: [Meal], nights: [SleepNight], pulse: [Date: Double], reference: NutritionReference,
                     calendar: Calendar, lookback: Int = 180) -> MealNights {
        guard let oldest = meals.map(\.date).min() else { return .empty }
        let recorded = nights.compactMap { night -> (day: Date, start: Date, end: Date, hours: Double)? in
            let sleep = night.mainSleep
            let hours = sleep.reduce(0) { $0 + $1.duration } / 3600
            // Less than three hours is a nap or a watch that was taken off.
            guard hours >= 3, let start = sleep.first?.start, let end = sleep.last?.end else { return nil }
            return (calendar.startOfDay(for: night.wakeDay), start, end, hours)
        }.sorted { $0.day < $1.day }
        let sorted = meals.sorted { $0.date < $1.date }

        var result: [MealNight] = []
        var next = 0
        for (index, night) in recorded.enumerated() where night.start > oldest {
            // The day since the last night, or eighteen hours when that night was not recorded.
            let limit = night.start.addingTimeInterval(-18 * 3600)
            let woke = index > 0 ? max(recorded[index - 1].end, limit) : limit
            while next < sorted.count, sorted[next].date < woke { next += 1 }
            var last = next
            while last < sorted.count, sorted[last].date < night.start { last += 1 }
            let eaten = Array(sorted[next..<last])
            guard !eaten.isEmpty else { continue }
            let earlier = recorded[max(0, index - 30)..<index]
            let month = calendar.date(byAdding: .day, value: -30, to: night.day) ?? night.day
            let before = earlier.filter { $0.day >= month }
            let pulses = before.compactMap { pulse[$0.day] }
            let isWhole = eaten.count >= 2 && NutritionLog.total(eaten)[.energy] >= 500
            result.append(MealNight(
                wakeDay: night.day, bedtime: night.start, meals: eaten, isWhole: isWhole,
                factors: DietFactor.present(in: eaten, bedtime: night.start, reference: reference),
                hours: night.hours, pulse: pulse[night.day],
                usualHours: before.count >= 4 ? mean(before.map(\.hours)) : nil, usualPulse: pulses.count >= 4 ? mean(pulses) : nil
            ))
        }
        result = Array(result.suffix(lookback))
        return MealNights(nights: result.reversed(), patterns: patterns(result.filter(\.isWhole)))
    }

    /// Every comparison, each judged with how many there are in mind.
    static func patterns(_ nights: [MealNight]) -> [DietPattern] {
        var patterns = DietFactor.allCases.flatMap { factor in
            NightOutcome.allCases.map { outcome -> DietPattern in
                let with = nights.filter { $0.factors.contains(factor) }.compactMap { $0.value(outcome) }
                let without = nights.filter { !$0.factors.contains(factor) }.compactMap { $0.value(outcome) }
                let enough = with.count >= leastEach && without.count >= leastEach && with.count + without.count >= leastNights
                return DietPattern(factor: factor, outcome: outcome, with: with, without: without,
                                   chance: enough ? chance(with, without) : 1, strength: enough ? .none : .waiting)
            }
        }
        let compared = Double(patterns.filter { $0.strength != .waiting }.count)
        for index in patterns.indices where patterns[index].strength != .waiting {
            guard let difference = patterns[index].difference, abs(difference) >= patterns[index].outcome.least else { continue }
            if patterns[index].chance * compared < 0.05 {
                patterns[index].strength = .clear
            } else if patterns[index].chance < 0.05 {
                patterns[index].strength = .possible
            }
        }
        return patterns
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    // MARK: Chance

    /// Welch's t-test, two-sided: how often two groups like these would differ this much by chance alone.
    static func chance(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count >= 2, b.count >= 2, let meanA = mean(a), let meanB = mean(b) else { return 1 }
        func variance(_ values: [Double], _ mean: Double) -> Double {
            values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
        }
        let partA = variance(a, meanA) / Double(a.count), partB = variance(b, meanB) / Double(b.count)
        let error = partA + partB
        // Values without any spread are not measurements of a body.
        guard error > 0 else { return 1 }
        let difference = meanA - meanB
        let t2: Double = difference * difference / error
        let spreadA: Double = partA * partA / Double(a.count - 1)
        let spreadB: Double = partB * partB / Double(b.count - 1)
        let freedom: Double = error * error / (spreadA + spreadB)
        return incompleteBeta(freedom / (freedom + t2), freedom / 2, 0.5)
    }

    /// The regularized incomplete beta function, by its continued fraction (Lentz's method).
    static func incompleteBeta(_ x: Double, _ a: Double, _ b: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        // The fraction converges fast on this side of the mean, and the other side is its mirror.
        if x > (a + 1) / (a + b + 2) { return 1 - incompleteBeta(1 - x, b, a) }
        // In small steps, each with its type: older compilers give up on the whole formula at once.
        let scale: Double = lgamma(a + b) - lgamma(a) - lgamma(b)
        let powers: Double = a * log(x) + b * log(1 - x)
        let front: Double = exp(scale + powers) / a
        let tiny = 1e-300
        var c = 1.0
        var d: Double = 1 - (a + b) * x / (a + 1)
        d = 1 / (abs(d) < tiny ? tiny : d)
        var fraction = d
        for step in 1...300 {
            let m = Double(step)
            let twice: Double = a + 2 * m
            let evenTop: Double = m * (b - m) * x
            let oddTop: Double = (a + m) * (a + b + m) * x
            let even: Double = evenTop / ((twice - 1) * twice)
            let odd: Double = -oddTop / (twice * (twice + 1))
            for numerator in [even, odd] {
                d = 1 + numerator * d
                d = 1 / (abs(d) < tiny ? tiny : d)
                c = 1 + numerator / c
                if abs(c) < tiny { c = tiny }
                fraction *= d * c
            }
            if abs(d * c - 1) < 1e-12 { break }
        }
        return min(max(front * fraction, 0), 1)
    }
}
