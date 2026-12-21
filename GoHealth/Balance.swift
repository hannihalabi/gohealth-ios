import Foundation

/**
 Fysisk aktivitet mot återhämtning. Every day gets an activity index from the five goals in Dagens mål (steps, energy,
 distance, pulse minutes and training), and a recovery index from heart rate variability and resting heart rate against the person's own
 normal and from the night's sleep. Where a day lands between the two says whether there is room for more or a need
 for rest. Wellness indicators made from the phone's and watch's data, not a medical assessment.
 */

/// How far back Aktivitet looks.
enum BalancePeriod: String, CaseIterable, Identifiable {
    case week, month

    var id: Self { self }
    var days: Int { self == .week ? 7 : 30 }
    var title: String { self == .week ? "Vecka" : "Månad" }
    var span: String { self == .week ? "Senaste 7 dagarna" : "Senaste 30 dagarna" }
}

/// One calendar day: what was done that day, the night that ended that morning and the body's signals.
struct BalanceDay: Identifiable, Equatable {
    /// Start of the day.
    let date: Date
    var steps: Double? = nil
    /// Active energy, kcal.
    var energy: Double? = nil
    /// Walking and running, km.
    var distance: Double? = nil
    /// Minutes with a pulse over 130; nil without a pulse that day.
    var pulseMinutes: Double? = nil
    /// Workout minutes; 0 on a day with activity data and no workout, nil with no data at all.
    var training: Double? = nil
    /// Hours asleep in the night that ended this morning.
    var sleep: Double? = nil
    /// Deep and REM sleep as a share of the night, where stages were recorded.
    var restorative: Double? = nil
    /// Heart rate variability (SDNN), the day's mean, ms.
    var hrv: Double? = nil
    var restingHeartRate: Double? = nil

    var id: Date { date }
}

/// Where an index lies, in four steps.
enum IndexBand: Int, CaseIterable {
    case low, moderate, good, high

    init(_ value: Double) {
        switch value {
        case ..<40: self = .low
        case ..<60: self = .moderate
        case ..<80: self = .good
        default: self = .high
        }
    }

    var lowerBound: Double { [0, 40, 60, 80][rawValue] }
    var activityTitle: String { ["Låg", "Måttlig", "Aktiv", "Mycket aktiv"][rawValue] }
    var recoveryTitle: String { ["Låg", "Måttlig", "God", "Hög"][rawValue] }
}

// MARK: - Activity

/// A day's activity, 0 to 100: a fifth for each of the five goals in Dagens mål, by how much of it was reached. Counted
/// as there, so the calendar, the gauge and the goals show the same number: a goal without a measurement gives nothing.
struct ActivityScore: Equatable {
    /// From here a day, a month or a year is green.
    static let green = 70.0

    enum Part: String, CaseIterable, Identifiable {
        case steps, energy, distance, pulse, training

        var id: Self { self }

        /// The everyday goal: steps, kcal, km, pulse minutes and minutes of training.
        var goal: Double {
            switch self {
            case .steps: 10_000
            case .energy: 500
            case .distance: 8
            case .pulse: PulseZones.goal
            case .training: 30
            }
        }

        func value(_ day: BalanceDay) -> Double? {
            switch self {
            case .steps: day.steps
            case .energy: day.energy
            case .distance: day.distance
            case .pulse: day.pulseMinutes
            case .training: day.training
            }
        }
    }

    /// Each part's points, at most 20; together the total.
    let points: [Part: Double]
    let total: Double

    /// nil for a day without any measurement.
    init?(_ day: BalanceDay) {
        guard Part.allCases.contains(where: { $0.value(day) != nil }) else { return nil }
        let most = 100 / Double(Part.allCases.count)
        points = Dictionary(uniqueKeysWithValues: Part.allCases.map { part in
            (part, most * min(max(part.value(day) ?? 0, 0) / part.goal, 1))
        })
        total = Part.allCases.reduce(0) { [points] in $0 + (points[$1] ?? 0) }
    }
}

/// The activity over a stretch of days: the mean of the days' scores and of each part.
struct ActivityIndex: Equatable {
    let total: Double
    let points: [ActivityScore.Part: Double]
    /// The mean of each part over the days it was measured.
    let averages: [ActivityScore.Part: Double]
    let days: Int

    init?(_ days: [BalanceDay]) {
        let scored = days.compactMap { day in ActivityScore(day).map { (day, $0) } }
        guard !scored.isEmpty else { return nil }
        let count = Double(scored.count)
        total = scored.reduce(0) { $0 + $1.1.total } / count
        var points: [ActivityScore.Part: Double] = [:]
        var averages: [ActivityScore.Part: Double] = [:]
        for part in ActivityScore.Part.allCases {
            points[part] = scored.reduce(0) { $0 + ($1.1.points[part] ?? 0) } / count
            let values = scored.compactMap { part.value($0.0) }
            if !values.isEmpty { averages[part] = values.reduce(0, +) / Double(values.count) }
        }
        self.points = points
        self.averages = averages
        self.days = scored.count
    }
}

/// A calendar year month by month, for the wheel. Counted as the calendar counts a month: every day with a measurement,
/// today included, so a month has the same number in both.
struct ActivityYear: Equatable {
    struct Month: Identifiable, Equatable {
        /// 1 for January to 12.
        let number: Int
        let start: Date
        /// nil without a measurement, as for the months to come.
        let index: ActivityIndex?
        /// The days in green.
        let green: Int
        var id: Int { number }
    }

    let year: Int
    let months: [Month]
    let index: ActivityIndex?
    let green: Int
}

// MARK: - Recovery

/// A morning's recovery, 0 to 100: heart rate variability 40 points and resting heart rate 25 against the person's own
/// normal, and the night's sleep 35. At the normal, each signal gives 75; a signal without data is left out.
struct RecoveryScore: Equatable {
    enum Part: String, CaseIterable, Identifiable {
        case hrv, restingHeartRate, sleep

        var id: Self { self }
        var title: String { ["hrv": "HRV", "restingHeartRate": "Vilopuls", "sleep": "Sömn"][rawValue]! }
        var weight: Double { [Part.hrv: 40, .restingHeartRate: 25, .sleep: 35][self]! }
    }

    /// The hours of sleep that give full points for length.
    static let sleepNeed = 8.0

    /// 0 to 100 for each signal there was.
    let scores: [Part: Double]
    let total: Double

    /// 20 % over the normal is full, 20 % under it 50.
    static func hrvScore(_ value: Double, normal: Double) -> Double {
        clamp(75 + 125 * (value / normal - 1))
    }

    /// 5 % under the normal is full, 5 % over it 50: a raised resting pulse is an early sign of strain.
    static func restingScore(_ value: Double, normal: Double) -> Double {
        clamp(75 - 500 * (value / normal - 1))
    }

    /// Length from four hours (none) to eight (full), 70 points; deep and REM sleep up to 40 % of the night, 30.
    static func sleepScore(hours: Double, restorative: Double?) -> Double {
        let length = min(max((hours - 4) / (sleepNeed - 4), 0), 1)
        guard let restorative else { return 100 * length }
        return 70 * length + 30 * min(max(restorative / 0.4, 0), 1)
    }

    init?(hrv: Double?, hrvNormal: Double?, restingHeartRate: Double?, restingNormal: Double?,
          sleep: Double?, restorative: Double?) {
        var scores: [Part: Double] = [:]
        if let hrv, let hrvNormal, hrvNormal > 0 { scores[.hrv] = Self.hrvScore(hrv, normal: hrvNormal) }
        if let restingHeartRate, let restingNormal, restingNormal > 0 {
            scores[.restingHeartRate] = Self.restingScore(restingHeartRate, normal: restingNormal)
        }
        if let sleep { scores[.sleep] = Self.sleepScore(hours: sleep, restorative: restorative) }
        guard !scores.isEmpty else { return nil }
        let weights = scores.keys.reduce(0) { $0 + $1.weight }
        self.scores = scores
        total = scores.reduce(0) { $0 + $1.value * $1.key.weight } / weights
    }

    /// The signal that pulls the day down the most, if any is under 60.
    var weakest: Part? {
        scores.filter { $0.value < 60 }.min { $0.value < $1.value }?.key
    }

    private static func clamp(_ value: Double) -> Double { min(max(value, 0), 100) }
}

// MARK: - Balance

/// Where a day lands between activity and recovery, split at 60 on both.
enum BalanceZone: CaseIterable {
    case ready, balanced, strained, recharge

    static let threshold = 60.0

    init(activity: Double, recovery: Double) {
        switch (activity >= Self.threshold, recovery >= Self.threshold) {
        case (false, true): self = .ready
        case (true, true): self = .balanced
        case (true, false): self = .strained
        case (false, false): self = .recharge
        }
    }

    var title: String {
        switch self {
        case .ready: "Redo för mer"
        case .balanced: "I balans"
        case .strained: "Hög belastning"
        case .recharge: "Ladda om"
        }
    }

    var advice: String {
        switch self {
        case .ready: "Kroppen är återhämtad. Det finns utrymme för mer rörelse eller ett hårdare pass."
        case .balanced: "Du rör dig mycket och återhämtar dig bra. Fortsätt så."
        case .strained: "Mycket aktivitet men svagare återhämtning. Prioritera sömn och lugnare dagar."
        case .recharge: "Både aktivitet och återhämtning är låga. Sömn och lätt rörelse hjälper kroppen igång."
        }
    }
}

// MARK: - The log

/// Consecutive days, oldest first, the last one today, with the indexes made from them.
struct BalanceLog: Equatable {
    let days: [BalanceDay]

    struct Sample: Equatable {
        let date: Date
        let value: Double
    }

    struct Night: Equatable {
        let wakeDay: Date
        let hours: Double
        let restorative: Double?
    }

    var today: BalanceDay? { days.last }

    /// The latest stretch of a period, ending today.
    func window(_ period: BalancePeriod) -> [BalanceDay] { days.suffix(period.days) }

    /// The activity over a stretch from whole days: today is still under way and counts only when it is alone.
    func activityIndex(_ window: [BalanceDay]) -> ActivityIndex? {
        let whole = window.count > 1 ? window.filter { $0.date != today?.date } : window
        return ActivityIndex(whole)
    }

    /// The calendar year, as far as the log reaches back.
    func year(_ year: Int, calendar: Calendar) -> ActivityYear {
        func green(_ days: [BalanceDay]) -> Int {
            days.filter { (ActivityScore($0)?.total ?? 0) >= ActivityScore.green }.count
        }
        let days = days.filter { calendar.component(.year, from: $0.date) == year }
        let byMonth = Dictionary(grouping: days) { calendar.component(.month, from: $0.date) }
        let months = (1...12).compactMap { number -> ActivityYear.Month? in
            guard let start = calendar.date(from: DateComponents(year: year, month: number, day: 1)) else { return nil }
            let own = byMonth[number] ?? []
            return ActivityYear.Month(number: number, start: start, index: ActivityIndex(own), green: green(own))
        }
        return ActivityYear(year: year, months: months, index: ActivityIndex(days), green: months.reduce(0) { $0 + $1.green })
    }

    /// The mean recovery over a stretch, this morning included.
    func recoveryIndex(_ window: [BalanceDay]) -> Double? {
        let scores = window.compactMap { recovery($0)?.total }
        return scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count)
    }

    /// A morning's recovery against the person's normal. For this morning a signal not yet measured today is taken
    /// from yesterday, as the watch measures HRV and resting pulse at different times of day.
    func recovery(_ day: BalanceDay) -> RecoveryScore? {
        guard let index = days.firstIndex(where: { $0.date == day.date }) else { return nil }
        let isToday = index == days.count - 1
        let hrv = isToday ? latest(\.hrv)?.value : day.hrv
        let resting = isToday ? latest(\.restingHeartRate)?.value : day.restingHeartRate
        return RecoveryScore(hrv: hrv, hrvNormal: normal(\.hrv, before: index),
                             restingHeartRate: resting, restingNormal: normal(\.restingHeartRate, before: index),
                             sleep: day.sleep, restorative: day.restorative)
    }

    /// This morning's signal, or yesterday's while today's is not measured yet.
    func latest(_ key: KeyPath<BalanceDay, Double?>) -> (value: Double, isYesterday: Bool)? {
        if let value = days.last?[keyPath: key] { return (value, false) }
        return days.dropLast().last?[keyPath: key].map { ($0, true) }
    }

    /// The person's normal: the mean of up to 30 days before, from at least four of them; with fewer, of every day.
    func normal(_ key: KeyPath<BalanceDay, Double?>, before index: Int) -> Double? {
        let prior = days[max(0, index - 30)..<min(index, days.count)].compactMap { $0[keyPath: key] }
        if prior.count >= 4 { return Self.mean(prior) }
        let all = days.compactMap { $0[keyPath: key] }
        return all.count >= 4 ? Self.mean(all) : nil
    }

    /// The usual range over the last 30 days: the mean plus and minus one standard deviation.
    func usualRange(_ key: KeyPath<BalanceDay, Double?>) -> ClosedRange<Double>? {
        let values = days.suffix(30).compactMap { $0[keyPath: key] }
        guard values.count >= 4 else { return nil }
        let mean = Self.mean(values)
        let sd = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)).squareRoot()
        return (mean - sd)...(mean + sd)
    }

    /// A centred mean over `radius` days on each side, for a calm curve through a month of daily values.
    static func centered(_ values: [Double?], radius: Int = 2) -> [Double?] {
        values.indices.map { index in
            guard values[index] != nil else { return nil }
            let near = values[max(0, index - radius)...min(values.count - 1, index + radius)].compactMap { $0 }
            return mean(near)
        }
    }

    /// Every day of the calendar month that `date` falls in, from the first.
    static func monthDays(of date: Date, calendar: Calendar) -> [Date] {
        guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
        var days: [Date] = []
        var day = month.start
        while day < month.end {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }

    /// The dates as calendar weeks from Monday, nil before the first and after the last.
    static func weeks(_ dates: [Date], calendar: Calendar) -> [[Date?]] {
        guard let first = dates.first else { return [] }
        let lead = (calendar.component(.weekday, from: first) + 5) % 7
        var cells: [Date?] = Array(repeating: nil, count: lead) + dates.map { Optional($0) }
        if cells.count % 7 != 0 { cells += Array(repeating: nil, count: 7 - cells.count % 7) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }

    /// The days from `lookback` days ago to today, from the measurements as Apple Hälsa gives them: daily totals,
    /// pulse minutes by the start of the day, workouts by their start, nights by the morning they end, and HRV and resting pulse as the day's mean.
    static func make(now: Date, lookback: Int = 90, calendar: Calendar, steps: [Sample], energy: [Sample],
                     distance: [Sample], pulseMinutes: [Date: Double] = [:], workouts: [Sample], nights: [Night],
                     hrv: [Sample], restingHeartRate: [Sample]) -> BalanceLog {
        let today = calendar.startOfDay(for: now)
        guard let first = calendar.date(byAdding: .day, value: -(lookback - 1), to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today) else { return BalanceLog(days: []) }
        func byDay(_ samples: [Sample], _ combine: ([Double]) -> Double) -> [Date: Double] {
            var grouped: [Date: [Double]] = [:]
            for sample in samples where sample.date >= first && sample.date < end {
                grouped[calendar.startOfDay(for: sample.date), default: []].append(sample.value)
            }
            return grouped.mapValues(combine)
        }
        let largest: ([Double]) -> Double = { $0.max() ?? 0 }
        let sum: ([Double]) -> Double = { $0.reduce(0, +) }
        let stepsByDay = byDay(steps, largest), energyByDay = byDay(energy, largest)
        let distanceByDay = byDay(distance, largest), trainingByDay = byDay(workouts, sum)
        let hrvByDay = byDay(hrv, mean), restingByDay = byDay(restingHeartRate, mean)
        var nightsByDay: [Date: Night] = [:]
        for night in nights {
            let day = calendar.startOfDay(for: night.wakeDay)
            if night.hours > nightsByDay[day]?.hours ?? -1 { nightsByDay[day] = night }
        }

        var days: [BalanceDay] = []
        var date = first
        while date <= today {
            var day = BalanceDay(date: date)
            day.steps = stepsByDay[date]
            day.energy = energyByDay[date]
            day.distance = distanceByDay[date]
            day.pulseMinutes = pulseMinutes[date]
            day.training = trainingByDay[date] ?? (day.steps != nil || day.energy != nil ? 0 : nil)
            day.sleep = nightsByDay[date]?.hours
            day.restorative = nightsByDay[date]?.restorative
            day.hrv = hrvByDay[date]
            day.restingHeartRate = restingByDay[date]
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return BalanceLog(days: days)
    }
}
