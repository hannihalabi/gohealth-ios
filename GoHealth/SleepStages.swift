import Foundation

/// The stages a night is recorded in. The raw values are HealthKit's sleep analysis values, so samples map straight
/// across; "in bed" (0) is not a stage and is left out. Garmin Connect writes light, deep and REM since 2023; a
/// source that only knows "asleep" gives unspecified sleep.
enum SleepStage: Int, CaseIterable {
    case unspecified = 1, awake = 2, light = 3, deep = 4, rem = 5

    var title: String {
        switch self {
        case .unspecified: "Sover"
        case .awake: "Vaken"
        case .light: "Lätt"
        case .deep: "Djup"
        case .rem: "REM"
        }
    }

    var isAsleep: Bool { self != .awake }
}

struct SleepSegment: Equatable {
    let start: Date
    let end: Date
    let stage: SleepStage

    var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// One night from one source, kept on the morning it ends (see `SleepNights.wakeDay`).
struct SleepNight: Identifiable, Equatable {
    let wakeDay: Date
    /// In time order. Gaps between them are time awake.
    let segments: [SleepSegment]
    let source: String

    var id: Date { wakeDay }

    private var asleepSegments: [SleepSegment] { segments.filter(\.stage.isAsleep) }

    /// From falling asleep to the last wake-up.
    var start: Date { asleepSegments.map(\.start).min() ?? wakeDay }
    var end: Date { asleepSegments.map(\.end).max() ?? wakeDay }

    var asleep: TimeInterval { SleepNights.merged(asleepSegments.map { DateInterval(start: $0.start, end: $0.end) }) }

    func duration(_ stage: SleepStage) -> TimeInterval {
        SleepNights.merged(segments.filter { $0.stage == stage }.map { DateInterval(start: $0.start, end: $0.end) })
    }

    /// Awake between falling asleep and the last wake-up: recorded awake time and gaps alike.
    var awake: TimeInterval { max(0, end.timeIntervalSince(start) - asleep) }

    /// Times awake for two minutes or more between falling asleep and the last wake-up.
    var awakenings: Int {
        var count = 0
        var reached = start
        for segment in asleepSegments.sorted(by: { $0.start < $1.start }) {
            if segment.start.timeIntervalSince(reached) >= 120 { count += 1 }
            reached = max(reached, segment.end)
        }
        return count
    }

    /// Light, deep or REM recorded, not only "asleep".
    var hasStages: Bool { segments.contains { [.light, .deep, .rem].contains($0.stage) } }

    /// The segments to draw: the recorded ones, with gaps between them shown as awake.
    var timeline: [SleepSegment] {
        var drawn: [SleepSegment] = []
        var reached = start
        for segment in segments.sorted(by: { $0.start < $1.start }) where segment.end > start && segment.start < end {
            if segment.start.timeIntervalSince(reached) >= 60 {
                drawn.append(SleepSegment(start: reached, end: segment.start, stage: .awake))
            }
            drawn.append(segment)
            reached = max(reached, segment.end)
        }
        return drawn
    }
}

/// A sleep sample as HealthKit gives it, without HealthKit, so the nights can be built and tested anywhere.
struct SleepSample {
    let start: Date
    let end: Date
    let value: Int
    let source: String
}

extension SleepNights {
    /// The nights with their stages, newest first. Each night comes from one source, so two devices never count twice:
    /// a source with stages before one without, then the one that recorded the most sleep.
    static func nights(_ samples: [SleepSample], now: Date, calendar: Calendar) -> [SleepNight] {
        var byNight: [Date: [String: [SleepSegment]]] = [:]
        for sample in samples {
            guard let stage = SleepStage(rawValue: sample.value) else { continue }
            let end = min(sample.end, now)
            guard end > sample.start else { continue }
            let night = wakeDay(forEnd: end, calendar: calendar)
            byNight[night, default: [:]][sample.source, default: []].append(SleepSegment(start: sample.start, end: end, stage: stage))
        }
        return byNight.compactMap { night, sources -> SleepNight? in
            let candidates = sources.map { source, segments in
                SleepNight(wakeDay: night, segments: segments.sorted { $0.start < $1.start }, source: source)
            }
            let best = candidates.max { lhs, rhs in
                if lhs.hasStages != rhs.hasStages { return !lhs.hasStages }
                if lhs.asleep != rhs.asleep { return lhs.asleep < rhs.asleep }
                return lhs.source > rhs.source
            }
            guard let best, best.asleep > 0 else { return nil }
            return best
        }
        .sorted { $0.wakeDay > $1.wakeDay }
    }

    /// "7 t 31 min", "57 min".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60) t \(minutes % 60) min" : "\(minutes) min"
    }
}

/// A night's three goals, equally important: time asleep, REM and little time awake.
enum SleepGoal: Int, CaseIterable, Identifiable {
    case asleep, rem, awake

    var id: Self { self }

    var title: String {
        switch self {
        case .asleep: "Sömntid"
        case .rem: "REM"
        case .awake: "Vaken tid"
        }
    }

    /// The time to reach, or to stay under for the time awake.
    var target: TimeInterval {
        switch self {
        case .asleep: SleepScore.asleepGoal
        case .rem: SleepScore.remGoal
        case .awake: SleepScore.awakeLimit
        }
    }

    /// The night's time; nil for REM without sleep stages.
    func seconds(_ night: SleepNight) -> TimeInterval? {
        switch self {
        case .asleep: night.asleep
        case .rem: night.hasStages ? night.duration(.rem) : nil
        case .awake: night.awake
        }
    }

    /// How much of the goal a time is, 0 to 1. Only a goal that is met gives 1.
    func share(_ seconds: TimeInterval) -> Double {
        switch self {
        case .asleep, .rem: min(1, max(0, seconds) / target)
        case .awake: seconds < target ? 1 : min(0.99, target / seconds)
        }
    }
}

/**
 GoHealth's own sleep score, 0 to 100, from what Apple Health holds; not Garmin's score, which Garmin keeps to itself.
 A third each for time asleep, REM and time awake, by how much of the goal was reached. Not a medical assessment.
 */
struct SleepScore: Equatable {
    struct Factor: Equatable, Identifiable {
        let goal: SleepGoal
        let seconds: TimeInterval
        /// 0 to 1: how much of the goal the night reached.
        let share: Double
        var id: SleepGoal { goal }
    }

    let total: Int
    let factors: [Factor]

    var rating: String { SleepScore.rating(Double(total) / 100) }
    /// How many of the three goals the night met.
    var reached: Int { factors.filter { $0.share >= 1 }.count }

    static func rating(_ share: Double) -> String {
        switch share {
        case 0.9...: "Utmärkt"
        case 0.7..<0.9: "Bra"
        case 0.45..<0.7: "Ganska bra"
        default: "Svagt"
        }
    }

    static let asleepGoal: TimeInterval = 7 * 3600
    static let remGoal: TimeInterval = 2 * 3600
    static let awakeLimit: TimeInterval = 30 * 60

    /// All three criteria must be met for 100. Without stages, REM is unknown and no score is assigned.
    static func make(_ night: SleepNight) -> SleepScore? {
        guard night.asleep > 0, night.hasStages else { return nil }
        let factors = SleepGoal.allCases.compactMap { goal in
            goal.seconds(night).map { Factor(goal: goal, seconds: $0, share: goal.share($0)) }
        }
        let earned = factors.reduce(0) { $0 + $1.share } / Double(factors.count)
        return SleepScore(total: factors.allSatisfy { $0.share >= 1 } ? 100 : min(99, Int((earned * 100).rounded())),
                          factors: factors)
    }

    /// Average REM over nights with stages. A night without stages cannot contribute a REM value.
    static func remAverage(_ nights: [SleepNight]) -> (seconds: TimeInterval, count: Int)? {
        let measured = nights.filter { $0.hasStages && $0.asleep > 0 }
        guard !measured.isEmpty else { return nil }
        return (measured.reduce(0) { $0 + $1.duration(.rem) } / Double(measured.count), measured.count)
    }
}
