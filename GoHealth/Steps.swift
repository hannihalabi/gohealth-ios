import Foundation

/**
 Steg day by day: today against 10 000, days in a row that got there, personal bests, the days, weeks and months, which
 weekdays you walk the most and how the days spread over activity levels. The days come from HealthStore, where Garmin's
 steps already count before the phone's while the watch is worn. A day without data is missing, not zero. Weeks run
 Monday to Sunday. Foundation only, so the tests can run it with swiftc.
 */
struct StepLog {
    /// The daily goal Aktivitet already uses.
    static let goal = 10_000.0
    /// Steps a minute in a brisk walk, for "about 15 minutes' walk".
    static let perMinute = 100.0
    /// Kilometres a step takes an adult, for a rough distance.
    static let stride = 0.00075

    let now: Date
    let calendar: Calendar
    /// Steps per day, keyed by the start of the day; nothing after today.
    let days: [Date: Double]

    init(days: [(date: Date, steps: Double)], now: Date, calendar: Calendar) {
        var calendar = calendar
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        self.calendar = calendar
        self.now = now
        let today = calendar.startOfDay(for: now)
        var byDay: [Date: Double] = [:]
        for day in days {
            let start = calendar.startOfDay(for: day.date)
            if start <= today, day.steps >= 0 { byDay[start] = day.steps }
        }
        self.days = byDay
    }

    var isEmpty: Bool { days.isEmpty }
    var today: Date { calendar.startOfDay(for: now) }
    var todaySteps: Double { days[today] ?? 0 }

    /// The day `back` days before today.
    func day(_ back: Int) -> Date {
        calendar.date(byAdding: .day, value: -back, to: today) ?? today
    }

    /// The whole days with data among the `count` before today, newest first.
    func previous(_ count: Int) -> [Double] {
        (1...max(count, 1)).compactMap { days[day($0)] }
    }

    /// The mean of the whole days with data among the `count` before today.
    func average(_ count: Int) -> Double? {
        let values = previous(count)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// How many of the whole days with data among the `count` before today had fewer steps than today so far.
    func beaten(_ count: Int) -> (beaten: Int, of: Int) {
        let values = previous(count)
        return (values.filter { $0 < todaySteps }.count, values.count)
    }

    /// The mean of the last `count` whole days and of the `count` before them; nil until the log reaches that far.
    func change(_ count: Int) -> (recent: Double, before: Double)? {
        guard let oldest = days.keys.min(), oldest <= day(2 * count) else { return nil }
        let recent = previous(count)
        let before = (count + 1...2 * count).compactMap { days[day($0)] }
        guard !recent.isEmpty, !before.isEmpty else { return nil }
        return (recent.reduce(0, +) / Double(recent.count), before.reduce(0, +) / Double(before.count))
    }

    // MARK: Streak

    struct Streak: Equatable {
        let current: Int
        let best: Int
        /// Whether today has already reached the goal and counts in `current`.
        let includesToday: Bool
    }

    /// Every day from the first with data to today, oldest first, and whether it reached the goal. A day without data
    /// did not.
    private var reached: [(date: Date, reached: Bool)] {
        guard let first = days.keys.min() else { return [] }
        var result: [(Date, Bool)] = []
        var date = first
        while date <= today {
            result.append((date, (days[date] ?? 0) >= Self.goal))
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return result
    }

    /// Days in a row with at least 10 000 steps. Today joins once it gets there; until then the streak runs to
    /// yesterday and is still alive.
    var streak: Streak {
        let days = reached.map(\.reached)
        var best = 0, run = 0
        for day in days {
            run = day ? run + 1 : 0
            best = max(best, run)
        }
        let today = days.last ?? false
        var current = 0
        for day in days.dropLast().reversed() {
            guard day else { break }
            current += 1
        }
        if today { current += 1 }
        return Streak(current: current, best: best, includesToday: today)
    }

    // MARK: Personal bests

    enum RecordKind: String, CaseIterable, Identifiable {
        case bestDay, bestWeek, bestMonth, longestStreak

        var id: Self { self }

        var title: String {
            switch self {
            case .bestDay: "Bästa dagen"
            case .bestWeek: "Bästa veckan"
            case .bestMonth: "Bästa månaden"
            case .longestStreak: "Längsta sviten"
            }
        }
    }

    struct Record: Identifiable {
        let kind: RecordKind
        /// Steps, steps a day for a week or month, or days for the streak.
        let value: Double
        /// The day; the Monday of the week; the first of the month; the last day of the streak.
        let date: Date
        var isNew = false

        var id: RecordKind { kind }
    }

    /// A week needs five days with data and a month twenty to count, so a single big day is not a best week.
    static let weekDays = 5
    static let monthDays = 20

    /// The bests in the order of RecordKind; a value has to be beaten, not equalled.
    var records: [Record] {
        var result: [Record] = []
        let sorted = days.sorted { $0.key < $1.key }
        if let top = sorted.reduce(nil, { (top: (key: Date, value: Double)?, day) in day.value > (top?.value ?? 0) ? day : top }) {
            result.append(Record(kind: .bestDay, value: top.value, date: top.key, isNew: top.key >= day(6)))
        }

        let thisWeek = start(of: .weekOfYear, today)
        let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeek) ?? thisWeek
        if let week = best(.weekOfYear, minimum: Self.weekDays) {
            result.append(Record(kind: .bestWeek, value: week.mean, date: week.start, isNew: week.start >= lastWeek))
        }

        let thisMonth = start(of: .month, today)
        let lastMonth = calendar.date(byAdding: .month, value: -1, to: thisMonth) ?? thisMonth
        if let month = best(.month, minimum: Self.monthDays) {
            result.append(Record(kind: .bestMonth, value: month.mean, date: month.start, isNew: month.start >= lastMonth))
        }

        let streak = streak
        if streak.best >= 2 {
            var run = 0
            for day in reached {
                run = day.reached ? run + 1 : 0
                if run == streak.best {
                    result.append(Record(kind: .longestStreak, value: Double(run), date: day.date))
                    break
                }
            }
        }
        return result
    }

    private func start(of unit: Calendar.Component, _ date: Date) -> Date {
        calendar.dateInterval(of: unit, for: date)?.start ?? date
    }

    /// The week or month with the highest mean a day, among those with at least `minimum` days with data.
    private func best(_ unit: Calendar.Component, minimum: Int) -> (start: Date, mean: Double)? {
        let groups = Dictionary(grouping: days, by: { start(of: unit, $0.key) })
        var top: (start: Date, mean: Double)?
        for (start, members) in groups.sorted(by: { $0.key < $1.key }) where members.count >= minimum {
            let mean = members.reduce(0) { $0 + $1.value } / Double(members.count)
            if mean > (top?.mean ?? 0) { top = (start, mean) }
        }
        return top
    }

    // MARK: Days, weeks and months

    struct Bar: Identifiable {
        let start: Date
        /// Steps for a day; the mean a day for a week or month. nil without data.
        let value: Double?
        let days: Int
        var id: Date { start }
    }

    /// The last `count` days, oldest first, today last.
    func daily(_ count: Int) -> [Bar] {
        (0..<count).reversed().map { back in
            let date = day(back)
            return Bar(start: date, value: days[date], days: days[date] == nil ? 0 : 1)
        }
    }

    /// The last `count` weeks or months, oldest first, the one going on last, each as its mean a day.
    func periods(_ unit: Calendar.Component, _ count: Int) -> [Bar] {
        let current = start(of: unit, today)
        return (0..<count).reversed().compactMap { back in
            guard let start = calendar.date(byAdding: unit, value: -back, to: current),
                  let end = calendar.date(byAdding: unit, value: 1, to: start) else { return nil }
            let values = days.filter { $0.key >= start && $0.key < end }.map(\.value)
            return Bar(start: start, value: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count),
                       days: values.count)
        }
    }

    /// The mean of each bar and the ones before it, up to `window`, over the bars with a value.
    static func trailingMean(_ bars: [Bar], window: Int) -> [Double?] {
        bars.indices.map { index in
            let values = bars[max(0, index - window + 1)...index].compactMap(\.value)
            return values.count < (window + 1) / 2 ? nil : values.reduce(0, +) / Double(values.count)
        }
    }

    /// The mean steps per weekday, Monday first, over the whole days of the last `weeks` weeks.
    func weekdays(weeks: Int) -> [Double?] {
        var sums = Array(repeating: 0.0, count: 7), counts = Array(repeating: 0, count: 7)
        for back in 1...(weeks * 7) {
            let date = day(back)
            guard let steps = days[date] else { continue }
            let index = (calendar.component(.weekday, from: date) + 5) % 7
            sums[index] += steps
            counts[index] += 1
        }
        return (0..<7).map { counts[$0] == 0 ? nil : sums[$0] / Double(counts[$0]) }
    }

    // MARK: Levels and the year

    /// Daily steps in four steps of activity.
    enum Level: Int, CaseIterable, Identifiable {
        case low, some, active, goal

        var id: Self { self }

        init(_ steps: Double) {
            self = steps >= 10_000 ? .goal : steps >= 7_500 ? .active : steps >= 5_000 ? .some : .low
        }

        var title: String {
            switch self {
            case .low: "Under 5 000"
            case .some: "5 000–7 499"
            case .active: "7 500–9 999"
            case .goal: "10 000 eller fler"
            }
        }
    }

    /// How many of the whole days with data among the `count` before today fell in each level.
    func levels(_ count: Int) -> [Level: Int] {
        var result = Dictionary(uniqueKeysWithValues: Level.allCases.map { ($0, 0) })
        for steps in previous(count) { result[Level(steps), default: 0] += 1 }
        return result
    }

    /// Steps since 1 January, today included, and the days that reached the goal.
    var year: (steps: Double, goalDays: Int, days: Int) {
        let january = start(of: .year, today)
        let values = days.filter { $0.key >= january }.map(\.value)
        return (values.reduce(0, +), values.filter { $0 >= Self.goal }.count, values.count)
    }

    // MARK: Words

    /// "8 424" with a Swedish space between the thousands.
    static func steps(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number.locale(Locale(identifier: "sv_SE")))
    }

    /// "2,9 milj." from a million, otherwise as `steps`.
    static func compact(_ value: Double) -> String {
        guard value >= 1_000_000 else { return steps(value) }
        let millions = (value / 100_000).rounded() / 10
        return millions.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "sv_SE"))) + " milj."
    }

    /// "1 dag" or "4 dagar".
    static func days(_ count: Int) -> String { count == 1 ? "1 dag" : "\(count) dagar" }

    /// Minutes of brisk walking for `steps`, rounded up to five.
    static func walkMinutes(_ steps: Double) -> Int {
        max(5, Int((steps / perMinute / 5).rounded(.up)) * 5)
    }
}
