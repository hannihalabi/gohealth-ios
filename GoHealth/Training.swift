import Foundation

/**
 Träning from the workouts: this week against 150 minutes, weeks in a row that got there, personal bests and the run
 pace. A workout counts on the day it started and a week runs Monday to Sunday, as in Sweden. Foundation only, so the
 tests can run it with swiftc.
 */
enum TrainingKind: String, CaseIterable, Identifiable {
    case running, cycling, strength, walking, swimming, hiking, other

    var id: Self { self }

    /// From the symbol HealthStore gives each workout.
    init(symbol: String) {
        self = switch symbol {
        case "figure.run": .running
        case "figure.outdoor.cycle": .cycling
        case "figure.strengthtraining.traditional": .strength
        case "figure.walk": .walking
        case "figure.pool.swim": .swimming
        case "figure.hiking": .hiking
        default: .other
        }
    }

    var title: String {
        switch self {
        case .running: "Löpning"
        case .cycling: "Cykling"
        case .strength: "Styrka"
        case .walking: "Promenad"
        case .swimming: "Simning"
        case .hiking: "Vandring"
        case .other: "Övrigt"
        }
    }

    var symbol: String {
        switch self {
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .strength: "figure.strengthtraining.traditional"
        case .walking: "figure.walk"
        case .swimming: "figure.pool.swim"
        case .hiking: "figure.hiking"
        case .other: "figure.mixed.cardio"
        }
    }
}

struct TrainingSession: Identifiable, Equatable {
    let id: UUID
    let title: String
    let kind: TrainingKind
    let start: Date
    let minutes: Double
    var kilometers: Double? = nil

    /// Minutes per kilometre, for runs of at least a kilometre.
    var pace: Double? {
        guard kind == .running, let kilometers, kilometers >= 1 else { return nil }
        return minutes / kilometers
    }
}

struct TrainingLog {
    /// WHO's weekly amount for adults, and the daily goal Aktivitet already uses.
    static let weeklyGoal = 150.0
    static let dailyGoal = 30.0
    /// Shorter runs are left out of the fastest pace, so a sprint to the bus is not a record.
    static let paceMinimum = 3.0

    /// Newest first; nothing after now.
    let sessions: [TrainingSession]
    let now: Date
    let calendar: Calendar

    init(sessions: [TrainingSession], now: Date, calendar: Calendar) {
        var calendar = calendar
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        self.calendar = calendar
        self.now = now
        self.sessions = sessions.filter { $0.start <= now && $0.minutes > 0 }.sorted { $0.start > $1.start }
    }

    var isEmpty: Bool { sessions.isEmpty }

    // MARK: Days and weeks

    struct Week: Identifiable {
        let start: Date
        let sessions: [TrainingSession]

        var id: Date { start }
        var minutes: Double { sessions.reduce(0) { $0 + $1.minutes } }
        var reached: Bool { minutes >= TrainingLog.weeklyGoal }

        func minutes(_ kind: TrainingKind) -> Double {
            sessions.filter { $0.kind == kind }.reduce(0) { $0 + $1.minutes }
        }
    }

    func weekStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    func weekNumber(_ date: Date) -> Int { calendar.component(.weekOfYear, from: date) }

    func week(starting start: Date) -> Week {
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        return Week(start: start, sessions: sessions.filter { $0.start >= start && $0.start < end })
    }

    var thisWeek: Week { week(starting: weekStart(now)) }

    /// The last `count` weeks, oldest first, this week last.
    func weeks(_ count: Int) -> [Week] {
        let current = weekStart(now)
        return (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .weekOfYear, value: -back, to: current).map(week(starting:))
        }
    }

    /// Every week from the first workout to this one, oldest first.
    var allWeeks: [Week] {
        guard let oldest = sessions.last else { return [] }
        let current = weekStart(now)
        var start = weekStart(oldest.start)
        var weeks: [Week] = []
        while start <= current {
            weeks.append(week(starting: start))
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { break }
            start = next
        }
        return weeks
    }

    func minutes(on day: Date) -> Double {
        sessions.filter { calendar.isDate($0.start, inSameDayAs: day) }.reduce(0) { $0 + $1.minutes }
    }

    /// This week's days, Monday first, with their minutes; nil for the days still to come.
    var thisWeekDays: [(date: Date, minutes: Double?)] {
        let start = weekStart(now)
        let today = calendar.startOfDay(for: now)
        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return (day, day > today ? nil : minutes(on: day))
        }
    }

    /// Days left in the week, today included.
    var daysLeftInWeek: Int {
        let start = weekStart(now)
        let today = calendar.startOfDay(for: now)
        let passed = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        return max(7 - passed, 1)
    }

    /// The mean of the last four whole weeks and of the four before them; nil until the log reaches that far back.
    var monthChange: (recent: Double, before: Double)? {
        let weeks = weeks(9).dropLast()
        guard weeks.count == 8, let oldest = sessions.last, oldest.start < weeks[weeks.startIndex + 1].start else {
            return nil
        }
        let before = weeks.prefix(4).reduce(0) { $0 + $1.minutes } / 4
        let recent = weeks.suffix(4).reduce(0) { $0 + $1.minutes } / 4
        return (recent, before)
    }

    // MARK: Streak

    struct Streak: Equatable {
        /// Weeks in a row up to now.
        let current: Int
        let best: Int
        /// Whether this week has already reached 150 minutes and counts in `current`.
        let includesThisWeek: Bool
    }

    /// Weeks in a row with at least 150 minutes. This week joins once it gets there; until then the streak runs to
    /// last week and is still alive.
    var streak: Streak {
        let reached = allWeeks.map(\.reached)
        var best = 0, run = 0
        for week in reached {
            run = week ? run + 1 : 0
            best = max(best, run)
        }
        let thisWeek = reached.last ?? false
        var current = 0
        for week in reached.dropLast().reversed() {
            guard week else { break }
            current += 1
        }
        if thisWeek { current += 1 }
        return Streak(current: current, best: best, includesThisWeek: thisWeek)
    }

    // MARK: Personal bests

    enum RecordKind: String, CaseIterable, Identifiable {
        case longestSession, bestWeek, longestStreak, fastestPace, longestRun, longestRide

        var id: Self { self }

        var title: String {
            switch self {
            case .longestSession: "Längsta passet"
            case .bestWeek: "Bästa veckan"
            case .longestStreak: "Längsta sviten"
            case .fastestPace: "Snabbaste löptempo"
            case .longestRun: "Längsta löprundan"
            case .longestRide: "Längsta cykelturen"
            }
        }
    }

    struct Record: Identifiable {
        let kind: RecordKind
        let value: Double
        /// When it was set: the session's start, or the Monday of the week.
        let date: Date
        var session: TrainingSession? = nil
        /// Set in the last seven days, or this week or last for the weeks.
        var isNew = false

        var id: RecordKind { kind }
    }

    /// The bests in the log, in the order of RecordKind; a value has to be beaten, not equalled, to take a record.
    var records: [Record] {
        var result: [Record] = []
        let lastWeek = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        func best(_ kind: RecordKind, lower: Bool = false, _ value: (TrainingSession) -> Double?) {
            var found: (value: Double, session: TrainingSession)?
            for session in sessions.reversed() {
                guard let candidate = value(session) else { continue }
                if let current = found?.value, lower ? candidate >= current : candidate <= current { continue }
                found = (candidate, session)
            }
            if let found {
                result.append(Record(kind: kind, value: found.value, date: found.session.start, session: found.session,
                                     isNew: found.session.start >= lastWeek))
            }
        }

        best(.longestSession) { $0.minutes }

        let weeks = allWeeks
        if let top = weeks.reduce(nil, { (top: Week?, week: Week) -> Week? in
            week.minutes > (top?.minutes ?? 0) ? week : top
        }) {
            let lastMonday = calendar.date(byAdding: .weekOfYear, value: -1, to: weekStart(now)) ?? now
            result.append(Record(kind: .bestWeek, value: top.minutes, date: top.start, isNew: top.start >= lastMonday))
        }

        let streak = streak
        if streak.best >= 2 {
            // The last week of the first run that long.
            var run = 0
            var end = weeks.last?.start ?? now
            for week in weeks {
                run = week.reached ? run + 1 : 0
                if run == streak.best { end = week.start; break }
            }
            result.append(Record(kind: .longestStreak, value: Double(streak.best), date: end))
        }

        best(.fastestPace, lower: true) { ($0.kilometers ?? 0) >= Self.paceMinimum ? $0.pace : nil }
        best(.longestRun) { $0.kind == .running ? $0.kilometers : nil }
        best(.longestRide) { $0.kind == .cycling ? $0.kilometers : nil }
        return result
    }

    // MARK: Mix and pace

    struct Share: Identifiable {
        let kind: TrainingKind
        let minutes: Double
        let sessions: Int
        var id: TrainingKind { kind }
    }

    /// The first day of the last `days` days, today included.
    func since(days: Int) -> Date {
        calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) ?? now
    }

    /// Minutes per kind over the last `days` days, most first.
    func mix(days: Int) -> [Share] {
        let start = since(days: days)
        let recent = sessions.filter { $0.start >= start }
        return Dictionary(grouping: recent, by: \.kind)
            .map { kind, sessions in Share(kind: kind, minutes: sessions.reduce(0) { $0 + $1.minutes }, sessions: sessions.count) }
            .sorted { $0.minutes == $1.minutes ? $0.kind.rawValue < $1.kind.rawValue : $0.minutes > $1.minutes }
    }

    /// Runs with a pace from the last `days` days, oldest first.
    func runs(days: Int) -> [TrainingSession] {
        let start = since(days: days)
        return sessions.filter { $0.pace != nil && $0.start >= start }.reversed()
    }

    /// The straight line through the runs' paces, as its value at the first and at the last run; nil for fewer than
    /// four runs.
    static func paceTrend(_ runs: [TrainingSession]) -> (first: Double, last: Double)? {
        let points = runs.compactMap { run in run.pace.map { (run.start, $0) } }
        guard points.count >= 4, let origin = points.first?.0 else { return nil }
        let xs = points.map { $0.0.timeIntervalSince(origin) / 86_400 }
        let ys = points.map(\.1)
        let count = Double(points.count)
        let meanX = xs.reduce(0, +) / count, meanY = ys.reduce(0, +) / count
        let spread = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
        guard spread > 0 else { return nil }
        let slope = zip(xs, ys).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) } / spread
        return (meanY + slope * (xs[0] - meanX), meanY + slope * (xs[xs.count - 1] - meanX))
    }

    // MARK: Words

    /// "5:47" for 5.78 minutes per kilometre.
    static func pace(_ minutes: Double) -> String {
        let seconds = Int((minutes * 60).rounded())
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    /// "45 min" under an hour, "1 h 12 min" over it and "3 h" on the hour.
    static func duration(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        guard total >= 60 else { return "\(total) min" }
        return total % 60 == 0 ? "\(total / 60) h" : "\(total / 60) h \(total % 60) min"
    }

    /// "5,2" with a Swedish decimal comma.
    static func kilometers(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "sv_SE")))
    }

    /// "1 vecka" or "3 veckor".
    static func weeks(_ count: Int) -> String { count == 1 ? "1 vecka" : "\(count) veckor" }
}
