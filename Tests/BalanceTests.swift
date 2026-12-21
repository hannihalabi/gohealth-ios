import Foundation

// Run with swiftc -parse-as-library GoHealth/Balance.swift GoHealth/PulseMinutes.swift Tests/BalanceTests.swift -o /tmp/balance-tests

@main
enum BalanceTests {
    static var failures = 0

    static func check(_ condition: Bool, _ label: String) {
        if !condition { failures += 1; print("FAILED: \(label)") }
    }

    static func near(_ value: Double?, _ expected: Double, _ tolerance: Double = 0.01) -> Bool {
        guard let value else { return false }
        return abs(value - expected) <= tolerance
    }

    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func day(_ number: Int, _ hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: number, hour: hour))!
        }

        // Activity: the five goals of Dagens mål, a fifth each. Every goal reached is 100, also past it.
        let full = ActivityScore(BalanceDay(date: day(1), steps: 12_000, energy: 650, distance: 9, pulseMinutes: 74, training: 45))!
        check(near(full.total, 100), "all goals reached: \(full.total)")
        let half = ActivityScore(BalanceDay(date: day(1), steps: 5_000, energy: 250, distance: 4, pulseMinutes: 5, training: 0))!
        check(near(half.total, 40), "half of four goals: \(half.total)")
        check(near(half.points[.steps], 10) && near(half.points[.training], 0), "the parts add up")
        // The same as Dagens mål: 84 % of the steps, 78 % of the distance and the other three reached is 92.
        let sunday = ActivityScore(BalanceDay(date: day(1), steps: 8_400, energy: 535, distance: 6.24, pulseMinutes: 74, training: 82))!
        check(near(sunday.total, (84 + 100 + 78 + 100 + 100) / 5.0), "the mean of the five goals: \(sunday.total)")
        // A goal without a measurement gives nothing, as its empty column in Dagens mål.
        let noWatch = ActivityScore(BalanceDay(date: day(1), steps: 10_000, training: 15))!
        check(near(noWatch.total, 30), "a goal not measured gives nothing: \(noWatch.total)")
        check(ActivityScore(BalanceDay(date: day(1))) == nil, "no data, no score")

        // Recovery at the normal: 75 from each signal; eight hours with 40 % deep and REM is full sleep.
        check(near(RecoveryScore.hrvScore(60, normal: 60), 75), "HRV at the normal")
        check(near(RecoveryScore.hrvScore(72, normal: 60), 100), "HRV 20 % over")
        check(near(RecoveryScore.hrvScore(48, normal: 60), 50), "HRV 20 % under")
        check(near(RecoveryScore.restingScore(63, normal: 60), 50), "resting pulse 5 % over")
        check(near(RecoveryScore.restingScore(57, normal: 60), 100), "resting pulse 5 % under")
        check(near(RecoveryScore.sleepScore(hours: 8, restorative: 0.4), 100), "a full night")
        check(near(RecoveryScore.sleepScore(hours: 6, restorative: 0.4), 65), "six hours: half the length points")
        check(near(RecoveryScore.sleepScore(hours: 6, restorative: nil), 50), "no stages: length only")
        let morning = RecoveryScore(hrv: 60, hrvNormal: 60, restingHeartRate: 60, restingNormal: 60,
                                    sleep: 8, restorative: 0.4)!
        check(near(morning.total, (75 * 40 + 75 * 25 + 100 * 35) / 100.0), "weighted: \(morning.total)")
        check(morning.weakest == nil, "nothing under 60")
        let tired = RecoveryScore(hrv: 45, hrvNormal: 60, restingHeartRate: 60, restingNormal: 60,
                                  sleep: 5, restorative: nil)!
        check(tired.weakest == .sleep, "five hours pulls the most: \(tired.scores)")
        let sleepOnly = RecoveryScore(hrv: 50, hrvNormal: nil, restingHeartRate: nil, restingNormal: nil,
                                      sleep: 8, restorative: nil)!
        check(near(sleepOnly.total, 100) && sleepOnly.scores.count == 1, "HRV without a normal is left out")

        check(IndexBand(39.9) == .low && IndexBand(40) == .moderate && IndexBand(79) == .good && IndexBand(80) == .high,
              "bands at 40, 60 and 80")
        check(BalanceZone(activity: 70, recovery: 80) == .balanced, "much of both")
        check(BalanceZone(activity: 40, recovery: 80) == .ready, "rested and little done")
        check(BalanceZone(activity: 70, recovery: 50) == .strained, "much done, little recovered")
        check(BalanceZone(activity: 30, recovery: 40) == .recharge, "little of both")

        // The log: ten days to 10 December at 15:00, steps every day, HRV high after a rest day.
        let now = day(10, 15)
        var steps: [BalanceLog.Sample] = [], hrv: [BalanceLog.Sample] = [], resting: [BalanceLog.Sample] = []
        var nights: [BalanceLog.Night] = []
        for number in 1...10 {
            steps.append(.init(date: day(number, 12), value: number == 10 ? 2_000 : 10_000))
            hrv.append(.init(date: day(number, 7), value: 60))
            hrv.append(.init(date: day(number, 22), value: number == 10 ? 80 : 60))
            if number < 10 { resting.append(.init(date: day(number, 8), value: 60)) }
            nights.append(.init(wakeDay: day(number), hours: 8, restorative: 0.4))
        }
        let log = BalanceLog.make(now: now, lookback: 14, calendar: calendar, steps: steps, energy: [], distance: [], pulseMinutes: [day(9): 12, day(2): 4],
                                  workouts: [.init(date: day(9, 18), value: 30), .init(date: day(9, 7), value: 20)],
                                  nights: nights, hrv: hrv, restingHeartRate: resting)
        check(log.days.count == 14 && log.today?.date == day(10), "fourteen days ending today")
        check(log.days.first?.steps == nil && log.days.first?.training == nil, "nothing before the first measurement")
        check(log.days[12].training == 50, "two workouts on 9 December: \(String(describing: log.days[12].training))")
        check(log.days[12].pulseMinutes == 12 && log.days[11].pulseMinutes == nil, "pulse minutes on their own day")
        check(log.days[11].training == 0, "a day with steps and no workout trained 0 minutes")
        check(near(log.today?.hrv, 70), "HRV is the day's mean")

        let week = log.window(.week)
        check(week.count == 7 && week.last?.date == day(10) && week.first?.date == day(4), "the week ends today")
        // One day alone, as in the calendar: its own values and score.
        let single = ActivityIndex([log.days[12]])!
        check(single.averages[.training] == 50 && single.total == ActivityScore(log.days[12])?.total, "a day's own index")
        // Whole days only: today's 2 000 steps do not pull the week down.
        let activity = log.activityIndex(week)!
        check(activity.days == 6, "six whole days")
        check(near(activity.averages[.steps], 10_000), "steps per day")
        check(near(activity.points[.steps], 20), "steps give a fifth")
        check(near(activity.points[.pulse], 20 / 6.0) && near(activity.averages[.pulse], 12), "one day of six with pulse minutes")

        // The year for the wheel: a month has the calendar's number, every day with a measurement and today with them.
        let year = log.year(2026, calendar: calendar)
        check(year.months.count == 12 && year.months.map(\.number) == Array(1...12), "twelve months")
        check(year.months[0].start == calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)), "January first")
        check(year.months[..<11].allSatisfy { $0.index == nil && $0.green == 0 }, "nothing before December")
        let scores = log.days.compactMap { ActivityScore($0)?.total }
        check(year.months[11].index?.days == 10 && near(year.months[11].index?.total, BalanceLog.mean(scores)), "December as in the calendar")
        check(near(year.index?.total, year.months[11].index!.total) && year.index?.days == 10, "the year from its days")
        check(near(year.months[11].index!.points.values.reduce(0, +), year.months[11].index!.total), "the goals add up to the month")
        check(log.year(2025, calendar: calendar).index == nil, "nothing in a year before the log")
        let active = BalanceLog(days: [BalanceDay(date: day(1), steps: 10_000, energy: 500, distance: 8, pulseMinutes: 5),
                                       BalanceDay(date: day(2), steps: 10_000, energy: 500, distance: 8, pulseMinutes: 4)])
        check(active.year(2026, calendar: calendar).green == 1, "green from 70")

        // This morning: HRV 70 against a normal of 60, resting pulse taken from yesterday, a full night.
        let today = log.recovery(log.today!)!
        check(near(today.scores[.hrv], RecoveryScore.hrvScore(70, normal: 60)), "HRV over the normal")
        check(near(today.scores[.restingHeartRate], 75), "yesterday's resting pulse for this morning")
        check(near(log.normal(\.hrv, before: 13), 60), "the normal from the days before")
        check(log.recoveryIndex(week) != nil, "a recovery index for the week")
        // Before the watch has measured this morning, yesterday's signal is used and said to be yesterday's.
        check(log.latest(\.hrv)?.isYesterday == false, "today's HRV is measured")
        var unmeasured = log.days
        unmeasured[unmeasured.count - 1].hrv = nil
        unmeasured[unmeasured.count - 2].hrv = 44
        let early = BalanceLog(days: unmeasured).latest(\.hrv)
        check(early?.value == 44 && early?.isYesterday == true, "yesterday's HRV: \(String(describing: early))")
        unmeasured[unmeasured.count - 2].hrv = nil
        check(BalanceLog(days: unmeasured).latest(\.hrv) == nil, "never older than yesterday")
        let range = log.usualRange(\.hrv)!
        check(range.lowerBound < 61 && range.upperBound > 62, "usual range around the mean: \(range)")

        let calm = BalanceLog.centered([10, 20, nil, 40, 50], radius: 1)
        check(near(calm[0], 15) && calm[2] == nil && near(calm[3], 45) && near(calm[1], 15),
              "centred mean keeps the gaps: \(calm)")

        // Tuesday 1 December first: one empty Monday, then a full row.
        let weeks = BalanceLog.weeks((1...10).map { day($0) }, calendar: calendar)
        check(weeks.count == 2 && weeks[0][0] == nil && weeks[0][1] == day(1) && weeks[1][3] == day(10)
              && weeks[1][4] == nil, "calendar weeks from Monday")

        let december = BalanceLog.monthDays(of: day(10, 15), calendar: calendar)
        check(december.count == 31 && december.first == day(1) && december.last == day(31), "all of December")
        check(BalanceLog.weeks(december, calendar: calendar).count == 5, "December 2026 spans five weeks")

        if failures == 0 { print("All balance tests passed") } else { print("\(failures) failed"); exit(1) }
    }
}
