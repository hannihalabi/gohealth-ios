import Foundation

// Run from the repository root with swiftc -parse-as-library GoHealth/DailyLog.swift Tests/DailyLogTests.swift
@main
enum DailyLogTests {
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
        let steps = [5_000.0, 7_500, 10_000]
        var days: [(date: Date, value: Double)] = []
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
        let log = DailyLog(days: days, goal: 10_000, edges: steps, now: now, calendar: calendar)

        check(log.days.count == 31 + 30 + 8, "every day once, nothing tomorrow: \(log.days.count)")
        check(log.todayValue == 8_400, "today so far")
        check(log.days[at(10, 26)] == 9_000, "the day after the clocks change")
        check(near(log.average(7), (12_000 + 10_000 + 9_999 + 11_000 + 10_500 + 10_200) / 6.0),
              "the week before today without the missing day: \(String(describing: log.average(7)))")
        check(log.beaten(7) == (0, 6), "8 400 so far is under every day of the week before")
        if let change = log.change(7) {
            check(near(change.recent, 63_699 / 6.0) && near(change.before, (15_000 + 4_000 + 5 * 8_000) / 7.0), "\(change)")
        } else {
            check(false, "the log reaches two weeks back")
        }
        check(DailyLog(days: [(at(12, 8), 5_000)], goal: 10_000, edges: steps, now: now, calendar: calendar).change(7) == nil, "one day is not a change")

        // 7 and 8 December reached the goal, 10 000 exactly is enough; 6 December at 9 999 did not. The best is
        // 3–5 December; the missing 2 December breaks 1 December off.
        check(log.streak == DailyLog.Streak(current: 2, best: 3, includesToday: false), "\(log.streak)")
        let later = DailyLog(days: days + [(at(12, 9, 18), 10_100)], goal: 10_000, edges: steps, now: now, calendar: calendar)
        check(later.streak == DailyLog.Streak(current: 3, best: 3, includesToday: true), "today joins: \(later.streak)")
        let tomorrow = DailyLog(days: Array(days.dropLast()), goal: 10_000, edges: steps, now: at(12, 10, 9), calendar: calendar)
        check(tomorrow.streak.current == 0, "today ended at 8 400: \(tomorrow.streak)")

        let records = Dictionary(uniqueKeysWithValues: log.records.map { ($0.kind, $0) })
        check(log.records.map(\.kind) == DailyLog.RecordKind.allCases, "every best, in order")
        check(near(records[.bestDay]?.value, 15_000) && records[.bestDay]?.date == at(12, 1)
              && records[.bestDay]?.isNew == false, "1 December is the best day, eight days ago")
        check(near(records[.bestWeek]?.value, 60_699 / 6.0) && records[.bestWeek]?.date == at(11, 30)
              && records[.bestWeek]?.isNew == true, "week 49 is last week; week 50 has only three days")
        check(near(records[.bestMonth]?.value, 9_000) && records[.bestMonth]?.date == at(10, 1)
              && records[.bestMonth]?.isNew == false, "October; December has only eight days")
        check(near(records[.longestStreak]?.value, 3) && records[.longestStreak]?.date == at(12, 5), "3–5 December")
        let fresh = DailyLog(days: days + [(at(12, 8), 16_000)], goal: 10_000, edges: steps, now: now, calendar: calendar)
        check(fresh.records.first?.isNew == true && near(fresh.records.first?.value, 16_000), "yesterday's best is new")
        let tie = DailyLog(days: [(at(12, 1), 12_000), (at(12, 8), 12_000)], goal: 10_000, edges: steps, now: now, calendar: calendar)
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

        let bars = [1.0, nil, 3, 5].enumerated().map { DailyLog.Bar(start: at(12, 1 + $0.offset), value: $0.element, days: 1) }
        let means = DailyLog.trailingMean(bars, window: 3)
        check(means[0] == nil && near(means[2], 2) && near(means[3], 4), "trailing mean over the bars with a value: \(means)")

        let weekdays = log.weekdays(weeks: 1)
        check(near(weekdays[0], 10_000) && near(weekdays[1], 12_000) && weekdays[2] == nil && near(weekdays[6], 9_999),
              "Monday first, today left out: \(weekdays)")

        let levels = log.levels(7)
        check(levels[.goal] == 5 && levels[.active] == 1 && levels[.some] == 0 && levels[.low] == 0, "\(levels)")
        check(log.level(4_999) == .low && log.level(5_000) == .some && log.level(7_500) == .active
              && log.level(10_000) == .goal, "level edges")
        check(log.range(.low) == (nil, 5_000) && log.range(.active) == (7_500, 10_000) && log.range(.goal) == (10_000, nil),
              "level ranges")

        let year = log.year
        check(near(year.total, 31 * 9_000 + 214_000 + 87_099) && year.goalDays == 6 && year.days == 69, "\(year)")

        func plain(_ text: String) -> String {
            text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
        }
        check(plain(DailyLog.number(8_424)) == "8 424", plain(DailyLog.number(8_424)))
        check(plain(DailyLog.compact(2_940_000)) == "2,9 milj." && plain(DailyLog.compact(84_000)) == "84 000",
              plain(DailyLog.compact(2_940_000)))
        check(DailyLog.days(1) == "1 dag" && DailyLog.days(3) == "3 dagar", "days")
        check(DailyLog.minutes(1_576, perMinute: 100) == 20 && DailyLog.minutes(300, perMinute: 100) == 5, "minutes of walking")
        check(DailyLog.minutes(120, perMinute: 4.5) == 30, "120 kcal of brisk walking")

        // Energi: 500 kcal a day, levels at 200, 350 and 500. Today's 534 already counts.
        let energy = DailyLog(days: [(at(12, 6), 520), (at(12, 7), 480), (at(12, 8), 500), (at(12, 9, 16), 534)],
                              goal: 500, edges: [200, 350, 500], now: now, calendar: calendar)
        check(energy.streak == DailyLog.Streak(current: 2, best: 2, includesToday: true), "\(energy.streak)")
        check(energy.level(480) == .active && energy.level(199) == .low && energy.level(500) == .goal, "energy levels")
        check(energy.records.first?.kind == .bestDay && near(energy.records.first?.value, 534)
              && energy.records.first?.isNew == true, "today is the best day so far")

        // Distans: 8 km, levels at 4, 6 and 8. 8,0 km exactly reaches the goal; 7,9 does not.
        let distance = DailyLog(days: [(at(12, 7), 7.9), (at(12, 8), 8.0), (at(12, 9, 16), 6.2)],
                                goal: 8, edges: [4, 6, 8], now: now, calendar: calendar)
        check(distance.streak == DailyLog.Streak(current: 1, best: 1, includesToday: false), "\(distance.streak)")
        check(distance.level(7.9) == .active && distance.level(5.9) == .some && distance.level(3.9) == .low, "distance levels")
        check(near(distance.average(2), 7.95) && distance.beaten(2) == (0, 2), "decimals average")

        let empty = DailyLog(days: [], goal: 10_000, edges: steps, now: now, calendar: calendar)
        check(empty.isEmpty && empty.records.isEmpty && empty.streak.best == 0 && empty.average(30) == nil
              && empty.year.days == 0, "nothing logged")

        print("Daily log tests passed: steps, energy and distance.")
    }
}
