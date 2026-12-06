import Foundation

/**
 Blodsocker: readings from the continuous glucose sensor the patient wears on the left shoulder, read through Apple
 Hälsa, and every measure the international consensus on CGM data uses (Battelino et al., Diabetes Care 2019), the
 tight range (3.9–7.8), the Glycemia Risk Index (Klonoff et al., 2023), the glucose management indicator, variation,
 the ambulatory glucose profile, low and high periods, and how each photographed meal moved the glucose.
 Values in mmol/L. Foundation only, so the tests can run it without the app.
 */

struct GlucoseReading: Codable, Equatable {
    let date: Date
    /// mmol/L
    let mmol: Double
}

// MARK: - Ranges

/// The five ranges of the consensus report, in mmol/L.
enum GlucoseBand: Int, CaseIterable, Identifiable {
    case veryLow, low, inRange, high, veryHigh

    var id: Int { rawValue }

    static let lowLimit = 3.9
    static let highLimit = 10.0
    static let tightHigh = 7.8

    static func of(_ mmol: Double) -> GlucoseBand {
        switch mmol {
        case ..<3.0: .veryLow
        case ..<lowLimit: .low
        case ...highLimit: .inRange
        case ...13.9: .high
        default: .veryHigh
        }
    }

    var title: String {
        switch self {
        case .veryLow: "Mycket lågt"
        case .low: "Lågt"
        case .inRange: "I målområdet"
        case .high: "Högt"
        case .veryHigh: "Mycket högt"
        }
    }

    var range: String {
        switch self {
        case .veryLow: "under 3,0"
        case .low: "3,0–3,8"
        case .inRange: "3,9–10,0"
        case .high: "10,1–13,9"
        case .veryHigh: "över 13,9"
        }
    }

    /// The consensus target. Low counts very low too, and high counts very high, as on an AGP report.
    var target: (share: Double, atLeast: Bool) {
        switch self {
        case .veryLow: (0.01, false)
        case .low: (0.04, false)
        case .inRange: (0.70, true)
        case .high: (0.25, false)
        case .veryHigh: (0.05, false)
        }
    }

    var targetLabel: String {
        "\(target.atLeast ? "över" : "under") \(Int((target.share * 100).rounded())) %"
    }

    /// The share the target is checked against: for low and high, with the range beyond them.
    func targetShare(_ shares: [GlucoseBand: Double]) -> Double {
        switch self {
        case .low: (shares[.low] ?? 0) + (shares[.veryLow] ?? 0)
        case .high: (shares[.high] ?? 0) + (shares[.veryHigh] ?? 0)
        default: shares[self] ?? 0
        }
    }

    func meetsTarget(_ shares: [GlucoseBand: Double]) -> Bool {
        let share = targetShare(shares)
        return target.atLeast ? share >= target.share : share < target.share
    }
}

// MARK: - Trend

/// Which way the glucose is heading, from the slope over the last quarter of an hour, as CGM apps show it.
enum GlucoseTrend: Equatable {
    case risingFast, rising, risingSlowly, steady, fallingSlowly, falling, fallingFast

    /// mmol/L per minute.
    init(rate: Double) {
        switch rate {
        case 0.11...: self = .risingFast
        case 0.06..<0.11: self = .rising
        case 0.03..<0.06: self = .risingSlowly
        case -0.03..<0.03: self = .steady
        case -0.06 ..< -0.03: self = .fallingSlowly
        case -0.11 ..< -0.06: self = .falling
        default: self = .fallingFast
        }
    }

    var title: String {
        switch self {
        case .risingFast: "Stiger snabbt"
        case .rising: "Stiger"
        case .risingSlowly: "Stiger långsamt"
        case .steady: "Stabilt"
        case .fallingSlowly: "Sjunker långsamt"
        case .falling: "Sjunker"
        case .fallingFast: "Sjunker snabbt"
        }
    }

    var symbol: String {
        switch self {
        case .risingFast, .rising: "arrow.up"
        case .risingSlowly: "arrow.up.right"
        case .steady: "arrow.right"
        case .fallingSlowly: "arrow.down.right"
        case .falling, .fallingFast: "arrow.down"
        }
    }

    var isFast: Bool { self == .risingFast || self == .fallingFast }
}

// MARK: - The readings

/// The readings over time, oldest first.
struct GlucoseLog {
    let readings: [GlucoseReading]
    let calendar: Calendar

    /// Longest gap one reading may stand for: past it, the sensor was off.
    static let maxGap: TimeInterval = 15 * 60

    init(readings: [GlucoseReading], calendar: Calendar = .current) {
        self.readings = readings.filter { $0.mmol.isFinite && $0.mmol > 0 }.sorted { $0.date < $1.date }
        var calendar = calendar
        calendar.firstWeekday = 2
        self.calendar = calendar
    }

    var latest: GlucoseReading? { readings.last }

    func readings(in interval: DateInterval) -> [GlucoseReading] {
        Array(readings[index(from: interval.start)..<max(index(from: interval.start), index(from: interval.end))])
    }

    /// The first reading at or after the time (a binary search: the page asks this thousands of times).
    private func index(from date: Date) -> Int {
        var low = 0, high = readings.count
        while low < high {
            let middle = (low + high) / 2
            if readings[middle].date < date { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The first reading after the time.
    private func index(after date: Date) -> Int {
        var low = 0, high = readings.count
        while low < high {
            let middle = (low + high) / 2
            if readings[middle].date <= date { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// From one time through another, both included.
    private func readings(from start: Date, through end: Date) -> ArraySlice<GlucoseReading> {
        let first = index(from: start), last = max(first, index(after: end))
        return readings[first..<last]
    }

    /// The usual time between readings: 1 minute for some sensors, 5 or 15 for others.
    var samplingInterval: TimeInterval {
        guard readings.count > 2 else { return 5 * 60 }
        let gaps = zip(readings.dropFirst(), readings).map { $0.date.timeIntervalSince($1.date) }.filter { $0 > 0 }.sorted()
        guard !gaps.isEmpty else { return 5 * 60 }
        return min(Self.maxGap, max(60, gaps[gaps.count / 2]))
    }

    /// The slope over the last fifteen minutes, if the latest reading is recent.
    func trend(now: Date) -> GlucoseTrend? {
        guard let latest, now.timeIntervalSince(latest.date) < 20 * 60 else { return nil }
        let recent = readings.filter { latest.date.timeIntervalSince($0.date) <= 15 * 60 }
        guard recent.count >= 2, let first = recent.first else { return nil }
        let xs = recent.map { $0.date.timeIntervalSince(first.date) / 60 }
        let ys = recent.map(\.mmol)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let sxx = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        guard sxx > 0 else { return nil }
        let sxy = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        return GlucoseTrend(rate: sxy / sxx)
    }

    func today(now: Date) -> DateInterval {
        let start = calendar.startOfDay(for: now)
        return DateInterval(start: start, end: max(now, start))
    }

    /// The last `days` days up to now.
    func lastDays(_ days: Int, now: Date) -> DateInterval {
        let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now
        return DateInterval(start: start, end: now)
    }

    func thisWeek(now: Date) -> DateInterval {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        return DateInterval(start: start, end: max(now, start))
    }

    func lastWeek(now: Date) -> DateInterval {
        let start = thisWeek(now: now).start
        return DateInterval(start: calendar.date(byAdding: .day, value: -7, to: start) ?? start, end: start)
    }

    func stats(in interval: DateInterval) -> GlucoseStats? {
        GlucoseStats.make(readings(in: interval), interval: interval, sampling: samplingInterval)
    }

    /// Each of the last `count` days, oldest first, with its statistics where it has readings.
    func days(_ count: Int, now: Date) -> [(day: Date, stats: GlucoseStats?)] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            return (day, stats(in: DateInterval(start: day, end: min(next, max(now, day)))))
        }
    }

    // MARK: Events

    /// Periods of at least fifteen minutes below 3.9 or above 10.0; one that comes back within fifteen minutes is
    /// the same period.
    func events(in interval: DateInterval) -> [GlucoseEvent] {
        let inside = readings(in: interval)
        var events: [GlucoseEvent] = []
        for isLow in [true, false] {
            var start: GlucoseReading?
            var last: GlucoseReading?
            var extreme = 0.0
            func close() {
                if let first = start, let end = last, end.date.timeIntervalSince(first.date) + samplingInterval >= 15 * 60 {
                    let kind: GlucoseEvent.Kind = isLow ? (extreme < 3.0 ? .veryLow : .low) : (extreme > 13.9 ? .veryHigh : .high)
                    events.append(GlucoseEvent(kind: kind, start: first.date, end: end.date.addingTimeInterval(samplingInterval),
                                               extreme: extreme))
                }
                start = nil
                last = nil
            }
            for reading in inside {
                let outside = isLow ? reading.mmol < GlucoseBand.lowLimit : reading.mmol > GlucoseBand.highLimit
                if outside {
                    if let previous = last, reading.date.timeIntervalSince(previous.date) > Self.maxGap { close() }
                    if start == nil { start = reading; extreme = reading.mmol }
                    extreme = isLow ? min(extreme, reading.mmol) : max(extreme, reading.mmol)
                    last = reading
                } else if let previous = last, reading.date.timeIntervalSince(previous.date) >= 15 * 60 {
                    close()
                }
            }
            close()
        }
        return events.sorted { $0.start > $1.start }
    }

    // MARK: The day as a profile

    /// The ambulatory glucose profile: for each half hour of the day, the 5th, 25th, 50th, 75th and 95th percentile
    /// of every reading within half an hour of it.
    func profile(in interval: DateInterval) -> [GlucoseProfilePoint] {
        let inside = readings(in: interval)
        guard inside.count >= 48 else { return [] }
        // Half-hour buckets; a point takes the half hour before and after it.
        var buckets = Array(repeating: [Double](), count: 48)
        for reading in inside {
            buckets[glucoseMinuteOfDay(reading.date, timeZone: calendar.timeZone) / 30].append(reading.mmol)
        }
        return stride(from: 0, through: 1440, by: 30).compactMap { centre -> GlucoseProfilePoint? in
            let bucket = centre / 30 % 48
            let values = (buckets[(bucket + 47) % 48] + buckets[bucket]).sorted()
            guard values.count >= 5 else { return nil }
            func percentile(_ p: Double) -> Double {
                let position = p * Double(values.count - 1)
                let lower = Int(position.rounded(.down)), upper = min(values.count - 1, lower + 1)
                return values[lower] + (values[upper] - values[lower]) * (position - Double(lower))
            }
            return GlucoseProfilePoint(minute: centre, p5: percentile(0.05), p25: percentile(0.25),
                                       p50: percentile(0.5), p75: percentile(0.75), p95: percentile(0.95))
        }
    }

    // MARK: Meals

    /// How the glucose answered a meal: the level before, the top within three hours or until the next meal, how long
    /// it took to get there and back, and the area above the level before over two hours.
    func response(to mealDate: Date, nextMeal: Date? = nil) -> MealGlucoseResponse? {
        let before = readings(from: mealDate.addingTimeInterval(-20 * 60), through: mealDate)
        guard let baseline = before.isEmpty ? nil : before.map(\.mmol).reduce(0, +) / Double(before.count) else { return nil }
        var end = mealDate.addingTimeInterval(3 * 3600)
        if let nextMeal, nextMeal > mealDate.addingTimeInterval(60 * 60) { end = min(end, nextMeal) }
        let after = Array(readings(from: mealDate, through: end).drop { $0.date <= mealDate })
        guard after.count >= 6, let last = after.last, last.date.timeIntervalSince(mealDate) >= 75 * 60,
              let peak = after.max(by: { $0.mmol < $1.mmol }) else { return nil }
        let back = after.first { $0.date > peak.date && $0.mmol <= baseline + 0.3 }
        // Trapezoids above the baseline over the first two hours, in mmol/L × hours.
        let window = ([GlucoseReading(date: mealDate, mmol: baseline)] + after.filter { $0.date.timeIntervalSince(mealDate) <= 2 * 3600 })
        let area = zip(window.dropFirst(), window).reduce(0.0) { sum, pair in
            let (b, a) = pair
            let hours = b.date.timeIntervalSince(a.date) / 3600
            guard hours <= Self.maxGap / 3600 else { return sum }
            return sum + (max(0, a.mmol - baseline) + max(0, b.mmol - baseline)) / 2 * hours
        }
        let curveStart = mealDate.addingTimeInterval(-20 * 60)
        let curve = readings(from: curveStart, through: end)
            .map { (minute: $0.date.timeIntervalSince(mealDate) / 60, mmol: $0.mmol) }
        return MealGlucoseResponse(baseline: baseline, peak: peak.mmol, rise: max(0, peak.mmol - baseline),
                                   minutesToPeak: peak.date.timeIntervalSince(mealDate) / 60,
                                   minutesBack: back.map { $0.date.timeIntervalSince(mealDate) / 60 },
                                   area: area, curve: curve)
    }

    /// Every meal with enough readings around it, newest first.
    func responses(to meals: [Meal]) -> [(meal: Meal, response: MealGlucoseResponse)] {
        let ordered = meals.sorted { $0.date < $1.date }
        return ordered.enumerated().compactMap { index, meal -> (Meal, MealGlucoseResponse)? in
            let next = index + 1 < ordered.count ? ordered[index + 1].date : nil
            return response(to: meal.date, nextMeal: next).map { (meal, $0) }
        }
        .reversed()
    }
}

/// One period below or above the target range.
struct GlucoseEvent: Identifiable, Equatable {
    enum Kind { case veryLow, low, high, veryHigh }

    let kind: Kind
    let start: Date
    let end: Date
    /// The lowest value in a low period, the highest in a high one.
    let extreme: Double

    var id: Date { start }
    var minutes: Double { end.timeIntervalSince(start) / 60 }
    var isLow: Bool { kind == .low || kind == .veryLow }

    var title: String {
        switch kind {
        case .veryLow: "Mycket lågt"
        case .low: "Lågt"
        case .high: "Högt"
        case .veryHigh: "Mycket högt"
        }
    }

    var band: GlucoseBand {
        switch kind {
        case .veryLow: .veryLow
        case .low: .low
        case .high: .high
        case .veryHigh: .veryHigh
        }
    }
}

struct GlucoseProfilePoint: Identifiable, Equatable {
    /// Minutes after midnight, 0 to 1440.
    let minute: Int
    let p5, p25, p50, p75, p95: Double
    var id: Int { minute }
}

struct MealGlucoseResponse: Equatable {
    let baseline: Double
    let peak: Double
    let rise: Double
    let minutesToPeak: Double
    /// When it was back within 0.3 of the level before, if it got there in the window.
    let minutesBack: Double?
    /// Incremental area under the curve over two hours, mmol/L × h.
    let area: Double
    /// From twenty minutes before the meal, in minutes after it.
    let curve: [(minute: Double, mmol: Double)]

    static func == (a: Self, b: Self) -> Bool {
        a.baseline == b.baseline && a.peak == b.peak && a.minutesToPeak == b.minutesToPeak && a.area == b.area
    }

    /// GoHealth's grading of a rise, for people without diabetes: under 2 mmol/L small, under 3 moderate, else large.
    enum Size: Int, Comparable {
        case small, moderate, large
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

        var title: String {
            switch self {
            case .small: "Litet svar"
            case .moderate: "Måttligt svar"
            case .large: "Stort svar"
            }
        }
    }

    var size: Size { rise < 2 ? .small : rise < 3 ? .moderate : .large }
    /// Above the tight range at the top.
    var spiked: Bool { peak > GlucoseBand.tightHigh }
}

// MARK: - Statistics

/// The consensus measures over an interval. Time in a range is weighted by how long each reading stands for, so a
/// sensor writing every minute and one writing every fifteen give the same shares.
struct GlucoseStats: Equatable {
    let interval: DateInterval
    let count: Int
    /// The share of the interval with readings.
    let coverage: Double
    let mean: Double
    let sd: Double
    /// Coefficient of variation, percent.
    let cv: Double
    let lowest: Double
    let highest: Double
    let shares: [GlucoseBand: Double]
    /// 3.9–7.8.
    let tightShare: Double
    /// Mean amplitude of glycaemic excursions: the average swing between turning points more than one SD apart.
    let mage: Double?
    let nightMean: Double?

    /// Glucose management indicator (Bergenstal et al., 2018), as HbA1c in mmol/mol.
    var gmiMmolMol: Double { 12.71 + 4.70587 * mean }
    /// The same in percent, as in some reports.
    var gmiPercent: Double { 3.31 + 0.02392 * mean * 18.016 }

    var inRange: Double { shares[.inRange] ?? 0 }
    var belowRange: Double { (shares[.low] ?? 0) + (shares[.veryLow] ?? 0) }
    var aboveRange: Double { (shares[.high] ?? 0) + (shares[.veryHigh] ?? 0) }

    /// Glycemia Risk Index, 0 (best) to 100: 3.0 × very low + 2.4 × low + 1.6 × very high + 0.8 × high, in percent.
    var gri: Double {
        let percent = { (band: GlucoseBand) in (shares[band] ?? 0) * 100 }
        return min(100, 3.0 * percent(.veryLow) + 2.4 * percent(.low) + 1.6 * percent(.veryHigh) + 0.8 * percent(.high))
    }

    var griZone: String {
        switch gri {
        case ..<20: "A"
        case ..<40: "B"
        case ..<60: "C"
        case ..<80: "D"
        default: "E"
        }
    }

    /// Enough data for the measures to hold: the consensus asks for 70 percent of the time.
    var isSufficient: Bool { coverage >= 0.7 }

    static func make(_ readings: [GlucoseReading], interval: DateInterval, sampling: TimeInterval) -> GlucoseStats? {
        let sorted = zip(readings, readings.dropFirst()).allSatisfy { $0.date <= $1.date }
            ? readings : readings.sorted { $0.date < $1.date }
        guard sorted.count >= 3 else { return nil }
        // Each reading stands for the time until the next, at most one gap and never past the interval.
        let weights: [Double] = sorted.indices.map { index in
            let next = index + 1 < sorted.count ? sorted[index + 1].date : min(interval.end, sorted[index].date.addingTimeInterval(sampling))
            let gap = next.timeIntervalSince(sorted[index].date)
            return gap > GlucoseLog.maxGap ? sampling : max(0, gap)
        }
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        let values = sorted.map(\.mmol)
        let mean = zip(values, weights).reduce(0) { $0 + $1.0 * $1.1 } / total
        let variance = zip(values, weights).reduce(0) { $0 + pow($1.0 - mean, 2) * $1.1 } / total
        let sd = sqrt(variance)
        var bands = Array(repeating: 0.0, count: GlucoseBand.allCases.count)
        var tight = 0.0
        for (value, weight) in zip(values, weights) {
            bands[GlucoseBand.of(value).rawValue] += weight / total
            if value >= GlucoseBand.lowLimit && value <= GlucoseBand.tightHigh { tight += weight / total }
        }
        var shares: [GlucoseBand: Double] = [:]
        for band in GlucoseBand.allCases where bands[band.rawValue] > 0 { shares[band] = bands[band.rawValue] }
        let zone = TimeZone.current
        let night = sorted.filter { glucoseMinuteOfDay($0.date, timeZone: zone) < 6 * 60 }.map(\.mmol)
        return GlucoseStats(
            interval: interval, count: sorted.count,
            coverage: min(1, total / max(1, interval.duration)),
            mean: mean, sd: sd, cv: mean > 0 ? sd / mean * 100 : 0,
            lowest: values.min() ?? 0, highest: values.max() ?? 0,
            shares: shares, tightShare: tight,
            mage: Self.mage(values, sd: sd),
            nightMean: night.count >= 6 ? night.reduce(0, +) / Double(night.count) : nil
        )
    }

    /// Turning points found with a hysteresis of one SD, so only swings larger than it count, as MAGE asks.
    static func mage(_ values: [Double], sd: Double) -> Double? {
        guard values.count >= 10, sd > 0 else { return nil }
        var turns: [Double] = []
        var candidate = values[0]
        var lowest = values[0], highest = values[0]
        var rising: Bool?
        for value in values.dropFirst() {
            switch rising {
            case nil:
                // Until the first swing, the lowest and highest so far are both candidates.
                lowest = min(lowest, value)
                highest = max(highest, value)
                if value - lowest >= sd { turns.append(lowest); rising = true; candidate = value }
                else if highest - value >= sd { turns.append(highest); rising = false; candidate = value }
            case true?:
                if value > candidate { candidate = value }
                else if candidate - value >= sd { turns.append(candidate); rising = false; candidate = value }
            case false?:
                if value < candidate { candidate = value }
                else if value - candidate >= sd { turns.append(candidate); rising = true; candidate = value }
            }
        }
        let swings = zip(turns.dropFirst(), turns).map { abs($0 - $1) }
        return swings.isEmpty ? nil : swings.reduce(0, +) / Double(swings.count)
    }
}

// MARK: - The targets

/**
 One measure against its target, for the wheel of key figures: 1 is the target met, more is better, capped at 1.5
 like the nutrient wheel. Time in and out of range and the variation use the consensus targets; GMI uses the Swedish
 upper limit for a normal HbA1c, 42 mmol/mol; the risk index zone A; and the sensor's data the consensus 70 percent.
 */
struct GlucoseTarget: Identifiable, Equatable {
    let id: String
    /// Around the wheel.
    let label: String
    let title: String
    let value: String
    let goal: String
    let ratio: Double
    /// Shorter value around the wheel, when the full one would crowd it.
    var brief: String? = nil

    static let ceiling = 1.5

    var met: Bool { ratio >= 1 }

    static func make(_ stats: GlucoseStats) -> [GlucoseTarget] {
        func percent(_ share: Double) -> String {
            share > 0 && share < 0.005 ? "< 1 %" : "\(Int((share * 100).rounded())) %"
        }
        /// Higher is better: the value over the target.
        func atLeast(_ value: Double, _ target: Double) -> Double { min(ceiling, value / target) }
        /// Lower is better: the target over the value, full when there is nothing.
        func atMost(_ value: Double, _ target: Double) -> Double {
            value <= target / 100 ? ceiling : min(ceiling, target / value)
        }
        return [
            GlucoseTarget(id: "inRange", label: "I mål", title: "Tid i målområdet", value: percent(stats.inRange),
                          goal: "över 70 %", ratio: atLeast(stats.inRange, 0.70)),
            GlucoseTarget(id: "below", label: "Lågt", title: "Tid under 3,9", value: percent(stats.belowRange),
                          goal: "under 4 %", ratio: atMost(stats.belowRange, 0.04)),
            GlucoseTarget(id: "above", label: "Högt", title: "Tid över 10,0", value: percent(stats.aboveRange),
                          goal: "under 25 %", ratio: atMost(stats.aboveRange, 0.25)),
            GlucoseTarget(id: "cv", label: "Jämnhet", title: "Variation (CV)", value: "\(Int(stats.cv.rounded())) %",
                          goal: "högst 36 %", ratio: atMost(stats.cv, 36)),
            GlucoseTarget(id: "gmi", label: "GMI", title: "Beräknat HbA1c",
                          value: "\(Int(stats.gmiMmolMol.rounded())) mmol/mol", goal: "under 42 mmol/mol",
                          ratio: atMost(stats.gmiMmolMol, 42)),
            GlucoseTarget(id: "gri", label: "Risk", title: "Riskindex (GRI)",
                          value: "\(Int(stats.gri.rounded())) · zon \(stats.griZone)", goal: "under 20, zon A",
                          ratio: atMost(stats.gri, 20), brief: "Zon \(stats.griZone)"),
            GlucoseTarget(id: "coverage", label: "Data", title: "Sensordata", value: percent(stats.coverage),
                          goal: "minst 70 % av tiden", ratio: atLeast(stats.coverage, 0.70))
        ]
    }
}

// MARK: - The glucose score

/**
 GoHealth's glucose score, 0 to 100: the risk index 50 (none from 60, zone D), time in the tight range 30 (full from
 98 percent, none at 70; people without diabetes spend about 96 percent there) and the variation 20 (full at a CV of 15
 percent or less, none at 36, the consensus ceiling). Not a medical assessment.
 */
struct GlucoseScore: Equatable {
    struct Factor: Equatable, Identifiable {
        let title: String
        let value: String
        let share: Double
        let weight: Double
        var id: String { title }
    }

    let total: Int
    let factors: [Factor]

    var rating: String { NutritionScore.rating(Double(total) / 100) }

    static func make(_ stats: GlucoseStats) -> GlucoseScore? {
        guard stats.count >= 24, stats.coverage >= 0.5 else { return nil }
        let clamp = { (value: Double) in min(1, max(0, value)) }
        let percent = { (share: Double) in "\(Int((share * 100).rounded())) %" }
        let factors = [
            Factor(title: "Risk för högt och lågt", value: "GRI \(Int(stats.gri.rounded())) · zon \(stats.griZone)",
                   share: clamp(1 - stats.gri / 60), weight: 50),
            Factor(title: "Tid i snävt område", value: "\(percent(stats.tightShare)) mellan 3,9 och 7,8",
                   share: clamp((stats.tightShare - 0.7) / 0.28), weight: 30),
            Factor(title: "Jämnhet", value: "Variation \(Int(stats.cv.rounded())) %",
                   share: clamp((36 - stats.cv) / 21), weight: 20)
        ]
        let earned = factors.reduce(0) { $0 + $1.share * $1.weight }
        let weights = factors.reduce(0) { $0 + $1.weight }
        return GlucoseScore(total: Int((earned / weights * 100).rounded()), factors: factors)
    }
}

/// What Hälsobetyg shows for blood glucose: the last fourteen days.
struct GlucoseGradeSnapshot: Equatable {
    let score: Int
    let timeInRange: Double
    let mean: Double
    /// Time in range day by day over the last seven days, oldest first, in percent.
    let trend: [Double]
    let readings: Int

    static func make(_ log: GlucoseLog, now: Date) -> GlucoseGradeSnapshot? {
        guard let stats = log.stats(in: log.lastDays(14, now: now)), let score = GlucoseScore.make(stats) else { return nil }
        let trend = log.days(7, now: now).compactMap { $0.stats.map { $0.inRange * 100 } }
        return GlucoseGradeSnapshot(score: score.total, timeInRange: stats.inRange, mean: stats.mean, trend: trend,
                                    readings: stats.count)
    }
}

/// Minutes after local midnight, without a calendar lookup per reading: the page reads thousands of them.
func glucoseMinuteOfDay(_ date: Date, timeZone: TimeZone = .current) -> Int {
    let seconds = Int(date.timeIntervalSince1970) + timeZone.secondsFromGMT(for: date)
    return ((seconds % 86_400) + 86_400) % 86_400 / 60
}

/// "5,8"
func glucoseNumber(_ mmol: Double) -> String {
    mmol.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "sv_SE")))
}
