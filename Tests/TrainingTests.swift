import Foundation

// Run from the repository root with swiftc -parse-as-library GoHealth/Training.swift Tests/TrainingTests.swift
@main
enum TrainingTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
        }
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.001 } ?? false }
        func session(_ kind: TrainingKind, _ start: Date, _ minutes: Double, _ kilometers: Double? = nil) -> TrainingSession {
            TrainingSession(id: UUID(), title: kind.title, kind: kind, start: start, minutes: minutes, kilometers: kilometers)
        }

        // Wednesday 9 December 2026 at 17:00 in Stockholm: week 50 began on Monday the 7th.
        let now = at(12, 9, 17)
        let sessions = [
            // Week 46, 9–15 Nov: 160 min.
            session(.running, at(11, 10, 18), 40, 6.0), session(.cycling, at(11, 14, 10), 120, 30),
            // Week 47: 80 min, the streak breaks.
            session(.strength, at(11, 19, 18), 80),
            // Week 48, 23–29 Nov: 150 min exactly is enough.
            session(.running, at(11, 24, 18), 30, 5.0), session(.strength, at(11, 26, 18), 120),
            // Week 49, 30 Nov–6 Dec: 200 min. Sunday 23:30 still belongs to week 49.
            session(.running, at(12, 1, 18), 35, 6.2), session(.walking, at(12, 6, 23, 30), 165, 9.0),
            // Week 50 so far: Tuesday and this morning. A short quick run is no pace record.
            session(.running, at(12, 8, 7), 10, 2.0), session(.running, at(12, 9, 7), 22, 4.0),
            // Later today is not here yet.
            session(.cycling, at(12, 9, 19), 60, 20)
        ]
        let log = TrainingLog(sessions: sessions, now: now, calendar: calendar)

        check(log.sessions.count == 9, "the ride tonight has not happened: \(log.sessions.count)")
        check(log.sessions.first?.start == at(12, 9, 7), "newest first")
        check(log.weekNumber(now) == 50, "ISO week 50: \(log.weekNumber(now))")
        check(log.weekStart(now) == at(12, 7, 0), "the week starts on Monday at midnight")
        check(near(log.thisWeek.minutes, 32), "this week: \(log.thisWeek.minutes)")
        check(near(log.minutes(on: now), 22), "today: \(log.minutes(on: now))")
        check(log.daysLeftInWeek == 5, "Wednesday to Sunday: \(log.daysLeftInWeek)")

        let days = log.thisWeekDays
        check(days.count == 7 && near(days[0].minutes, 0) && near(days[1].minutes, 10) && near(days[2].minutes, 22),
              "Monday, Tuesday and today: \(days.map(\.minutes))")
        check(days[3].minutes == nil && days[6].minutes == nil, "the days to come have no value yet")

        let weeks = log.weeks(5)
        check(weeks.map { log.weekNumber($0.start) } == [46, 47, 48, 49, 50], "five weeks, oldest first")
        check(weeks.map(\.minutes) == [160, 80, 150, 200, 32], "minutes per week: \(weeks.map(\.minutes))")
        check(near(weeks[3].minutes(.walking), 165), "late Sunday walk in week 49")

        // 48 and 49 reached 150; this week has not yet but the streak is alive. The best is 2.
        check(log.streak == TrainingLog.Streak(current: 2, best: 2, includesThisWeek: false), "\(log.streak)")
        let later = TrainingLog(sessions: sessions + [session(.cycling, at(12, 9, 12), 120, 40)], now: now, calendar: calendar)
        check(later.streak == TrainingLog.Streak(current: 3, best: 3, includesThisWeek: true),
              "this week joins once it reaches 150: \(later.streak)")
        let lapsed = TrainingLog(sessions: sessions, now: at(12, 15, 12), calendar: calendar)
        check(lapsed.streak.current == 0 && lapsed.streak.best == 2, "week 50 ended under 150: \(lapsed.streak)")

        let records = Dictionary(uniqueKeysWithValues: log.records.map { ($0.kind, $0) })
        check(near(records[.longestSession]?.value, 165) && records[.longestSession]?.isNew == true,
              "Sunday's walk is the longest, and from the last seven days")
        check(near(records[.bestWeek]?.value, 200) && records[.bestWeek]?.isNew == true, "week 49 is last week: new")
        check(near(records[.longestStreak]?.value, 2) && records[.longestStreak]?.date == at(11, 30, 0),
              "two weeks, ending with week 49")
        check(near(records[.fastestPace]?.value, 5.5) && records[.fastestPace]?.isNew == true,
              "this morning's 4 km at 5:30 beats 30 min over 5 km; the 2 km run is too short")
        check(near(records[.longestRun]?.value, 6.2), "longest run 6.2 km")
        check(near(records[.longestRide]?.value, 30) && records[.longestRide]?.isNew == false,
              "the ride tonight does not count; 14 November is not new")
        check(log.records.map(\.kind) == TrainingLog.RecordKind.allCases, "every best, in order")

        // A tie does not take the record from the first.
        let tie = TrainingLog(sessions: [session(.cycling, at(12, 1, 10), 60, 20), session(.cycling, at(12, 8, 10), 60, 20)],
                              now: now, calendar: calendar)
        check(tie.records.first { $0.kind == .longestSession }?.date == at(12, 1, 10), "the first keeps a tie")
        check(!tie.records.contains { $0.kind == .longestStreak }, "no streak of one")
        check(!tie.records.contains { $0.kind == .fastestPace }, "no runs, no pace")

        let mix = log.mix(days: 30)
        check(mix.first?.kind == .strength && near(mix.first?.minutes, 200), "strength leads the month: \(mix.map(\.kind))")
        check(mix.first { $0.kind == .running }?.sessions == 5, "five runs since 10 November")
        check(log.since(days: 30) == at(11, 10, 0), "30 days with today")

        let runs = log.runs(days: 60)
        check(runs.map(\.start) == [at(11, 10, 18), at(11, 24, 18), at(12, 1, 18), at(12, 8, 7), at(12, 9, 7)],
              "runs oldest first")
        let steady = (0..<5).map { session(.running, at(11, 2 + 7 * $0, 18), 30 - Double($0), 5) }
        if let trend = TrainingLog.paceTrend(steady) {
            check(near(trend.first, 6) && near(trend.last, 5.2), "12 seconds quicker each week: \(trend)")
        } else {
            check(false, "five runs make a trend")
        }
        check(TrainingLog.paceTrend(Array(steady.prefix(3))) == nil, "three runs are too few")

        // The last four whole weeks against the four before: only once the log starts in the first of the eight.
        check(log.monthChange == nil, "the log starts in week 46, after 42")
        let longer = TrainingLog(sessions: sessions + [session(.walking, at(10, 13, 10), 60)], now: now, calendar: calendar)
        if let change = longer.monthChange {
            check(near(change.recent, (160 + 80 + 150 + 200) / 4) && near(change.before, 15), "\(change)")
        } else {
            check(false, "a walk in week 42 reaches eight weeks back")
        }
        let short = TrainingLog(sessions: [session(.running, at(12, 1, 18), 30, 5)], now: now, calendar: calendar)
        check(short.monthChange == nil, "a week of data is not a change")

        check(TrainingLog.pace(5.78) == "5:47" && TrainingLog.pace(6) == "6:00" && TrainingLog.pace(5.999) == "6:00",
              "pace as minutes and seconds")
        check(TrainingLog.duration(45) == "45 min" && TrainingLog.duration(72) == "1 h 12 min" && TrainingLog.duration(180) == "3 h",
              "durations")
        check(TrainingLog.kilometers(5.25) == "5,3" || TrainingLog.kilometers(5.25) == "5,2", "decimal comma")
        check(TrainingLog.weeks(1) == "1 vecka" && TrainingLog.weeks(4) == "4 veckor", "weeks")
        check(TrainingKind(symbol: "figure.run") == .running && TrainingKind(symbol: "figure.yoga") == .other, "kinds")

        let empty = TrainingLog(sessions: [], now: now, calendar: calendar)
        check(empty.isEmpty && empty.records.isEmpty && empty.streak.best == 0 && empty.allWeeks.isEmpty, "nothing logged")

        print("Training tests passed.")
    }
}
