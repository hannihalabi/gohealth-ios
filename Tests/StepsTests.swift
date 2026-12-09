import Foundation

// Run from the repository root with swiftc -parse-as-library GoHealth/Steps.swift Tests/StepsTests.swift
@main
enum StepsTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
        }
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.01 } ?? false }

        // Wednesday 9 December 2026 at 17:00 in Stockholm.
        let now = at(12, 9, 17)
        var days: [(date: Date, steps: Double)] = []
        // October at 9 000 a day, across the clocks going back on the 25th; 1–22 November at 7 000; 23–29 at 8 000.
        for day in 1...31 { days.append((at(10, day, 12), 9_000)) }
        for day in 1...22 { days.append((at(11, day), 7_000)) }
        for day in 23...29 { days.append((at(11, day), 8_000)) }
        days += [
            (at(11, 30), 4_000), (at(12, 1), 15_000),
            // 2 December has no data.
            (at(12, 3), 10_200), (at(12, 4), 10_500), (at(12, 5), 11_000), (at(12, 6), 9_999),
            (at(12, 7), 10_000), (at(12, 8), 12_000), (at(12, 9, 16), 8_400),
            // Tomorrow is not here yet.
            (at(12, 10), 20_000)
        ]
        let log = StepLog(days: days, now: now, calendar: calendar)

        check(log.days.count == 31 + 30 + 8, "every day once, nothing tomorrow: \(log.days.count)")
        check(log.todaySteps == 8_400, "today so far")
        check(log.days[at(10, 26)] == 9_000, "the day after the clocks change")
        check(near(log.average(7), (12_000 + 10_000 + 9_999 + 11_000 + 10_500 + 10_200) / 6.0),
              "the week before today without the missing day: \(String(describing: log.average(7)))")
        check(log.beaten(7) == (0, 6), "8 400 so far is under every day of the week before")
        if let change = log.change(7) {
            check(near(change.recent, 63_699 / 6.0) && near(change.before, (15_000 + 4_000 + 5 * 8_000) / 7.0), "\(change)")
        } else {
            check(false, "the log reaches two weeks back")
        }
        check(StepLog(days: [(at(12, 8), 5_000)], now: now, calendar: calendar).change(7) == nil, "one day is not a change")

        // 7 and 8 December reached the goal, 10 000 exactly is enough; 6 December at 9 999 did not. The best is
        // 3–5 December; the missing 2 December breaks 1 December off.
        check(log.streak == StepLog.Streak(current: 2, best: 3, includesToday: false), "\(log.streak)")
        let later = StepLog(days: days + [(at(12, 9, 18), 10_100)], now: now, calendar: calendar)
        check(later.streak == StepLog.Streak(current: 3, best: 3, includesToday: true), "today joins: \(later.streak)")
        let tomorrow = StepLog(days: Array(days.dropLast()), now: at(12, 10, 9), calendar: calendar)
        check(tomorrow.streak.current == 0, "today ended at 8 400: \(tomorrow.streak)")

        let records = Dictionary(uniqueKeysWithValues: log.records.map { ($0.kind, $0) })
        check(log.records.map(\.kind) == StepLog.RecordKind.allCases, "every best, in order")
        check(near(records[.bestDay]?.value, 15_000) && records[.bestDay]?.date == at(12, 1)
              && records[.bestDay]?.isNew == false, "1 December is the best day, eight days ago")
        check(near(records[.bestWeek]?.value, 60_699 / 6.0) && records[.bestWeek]?.date == at(11, 30)
              && records[.bestWeek]?.isNew == true, "week 49 is last week; week 50 has only three days")
        check(near(records[.bestMonth]?.value, 9_000) && records[.bestMonth]?.date == at(10, 1)
              && records[.bestMonth]?.isNew == false, "October; December has only eight days")
        check(near(records[.longestStreak]?.value, 3) && records[.longestStreak]?.date == at(12, 5), "3–5 December")
        let fresh = StepLog(days: days + [(at(12, 8), 16_000)], now: now, calendar: calendar)
        check(fresh.records.first?.isNew == true && near(fresh.records.first?.value, 16_000), "yesterday's best is new")
        let tie = StepLog(days: [(at(12, 1), 12_000), (at(12, 8), 12_000)], now: now, calendar: calendar)
        check(tie.records.first?.date == at(12, 1), "the first keeps a tie")
        check(!tie.records.contains { $0.kind == .longestStreak || $0.kind == .bestWeek }, "no streak of one, no full week")

        check(log.daily(5).map(\.value) == [11_000, 9_999, 10_000, 12_000, 8_400], "five days, oldest first")
        check(log.daily(8).first?.value == nil && log.daily(8).first?.days == 0, "2 December is empty")
        let weeks = log.periods(.weekOfYear, 3)
        check(weeks.map(\.start) == [at(11, 23), at(11, 30), at(12, 7)] && weeks.map(\.days) == [7, 6, 3], "\(weeks)")
        check(near(weeks[0].value, 8_000) && near(weeks[2].value, 30_400 / 3.0), "means a day")
        let months = log.periods(.month, 3)
        check(months.map(\.start) == [at(10, 1), at(11, 1), at(12, 1)] && months.map(\.days) == [31, 30, 8], "\(months)")
        check(near(months[1].value, 214_000 / 30.0) && near(months[2].value, 87_099 / 8.0), "month means")

        let bars = [1.0, nil, 3, 5].enumerated().map { StepLog.Bar(start: at(12, 1 + $0.offset), value: $0.element, days: 1) }
        let means = StepLog.trailingMean(bars, window: 3)
        check(means[0] == nil && near(means[2], 2) && near(means[3], 4), "trailing mean over the bars with a value: \(means)")

        let weekdays = log.weekdays(weeks: 1)
        check(near(weekdays[0], 10_000) && near(weekdays[1], 12_000) && weekdays[2] == nil && near(weekdays[6], 9_999),
              "Monday first, today left out: \(weekdays)")

        let levels = log.levels(7)
        check(levels[.goal] == 5 && levels[.active] == 1 && levels[.some] == 0 && levels[.low] == 0, "\(levels)")
        check(StepLog.Level(4_999) == .low && StepLog.Level(5_000) == .some && StepLog.Level(7_500) == .active
              && StepLog.Level(10_000) == .goal, "level edges")

        let year = log.year
        check(near(year.steps, 31 * 9_000 + 214_000 + 87_099) && year.goalDays == 6 && year.days == 69, "\(year)")

        func plain(_ text: String) -> String {
            text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
        }
        check(plain(StepLog.steps(8_424)) == "8 424", plain(StepLog.steps(8_424)))
        check(plain(StepLog.compact(2_940_000)) == "2,9 milj." && plain(StepLog.compact(84_000)) == "84 000",
              plain(StepLog.compact(2_940_000)))
        check(StepLog.days(1) == "1 dag" && StepLog.days(3) == "3 dagar", "days")
        check(StepLog.walkMinutes(1_576) == 20 && StepLog.walkMinutes(300) == 5, "minutes of walking")

        let empty = StepLog(days: [], now: now, calendar: calendar)
        check(empty.isEmpty && empty.records.isEmpty && empty.streak.best == 0 && empty.average(30) == nil
              && empty.year.days == 0, "nothing logged")

        print("Steps tests passed.")
    }
}
