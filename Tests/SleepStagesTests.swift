import Foundation

// Run with swiftc GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/SleepYear.swift Tests/SleepStagesTests.swift -o /tmp/sleep-stages-tests

@main
enum SleepStagesTests {
    static var failures = 0

    static func check(_ condition: Bool, _ label: String) {
        if !condition { failures += 1; print("FAILED: \(label)") }
    }

    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        func sample(_ from: Date, _ to: Date, _ stage: SleepStage, _ source: String = "Garmin") -> SleepSample {
            SleepSample(start: from, end: to, value: stage.rawValue, source: source)
        }
        let now = at(5, 12)

        // Garmin with stages, a five-minute gap at 02:00; the iPhone's own "asleep" the same night.
        let garmin = [
            sample(at(4, 23, 40), at(5, 0, 40), .light),
            sample(at(5, 0, 40), at(5, 1, 40), .deep),
            sample(at(5, 1, 40), at(5, 2, 0), .rem),
            sample(at(5, 2, 5), at(5, 6, 0), .light),
            sample(at(5, 6, 0), at(5, 6, 30), .awake),
            sample(at(5, 6, 30), at(5, 7, 0), .rem),
            SleepSample(start: at(4, 23, 0), end: at(5, 7, 10), value: 0, source: "Garmin")  // in bed: not a stage
        ]
        let iphone = [sample(at(4, 23, 0), at(5, 7, 30), .unspecified, "iPhone")]
        let nights = SleepNights.nights(garmin + iphone, now: now, calendar: calendar)
        check(nights.count == 1, "one night")
        let night = nights[0]
        check(night.source == "Garmin", "the source with stages wins over a longer one without")
        check(night.wakeDay == calendar.startOfDay(for: at(5, 0)), "kept on the morning it ends")
        check(night.start == at(4, 23, 40) && night.end == at(5, 7, 0), "from falling asleep to the last wake-up")
        check(night.duration(.deep) == 3600, "deep sleep one hour")
        check(night.duration(.rem) == 50 * 60, "REM in two parts")
        check(night.asleep == (7 * 60 + 20 - 35) * 60, "asleep: the night less the gap and the awake half hour")
        check(night.awake == 35 * 60, "awake: gap and recorded awake time")
        check(night.awakenings == 2, "two wake-ups: the gap and the recorded one")
        check(night.timeline.contains { $0.stage == .awake && $0.start == at(5, 2, 0) && $0.end == at(5, 2, 5) },
              "the gap is drawn as awake")
        check(night.hasStages, "has stages")

        // A source without sleep stages has no measured REM and cannot receive a score.
        let plain = SleepNights.nights(iphone, now: now, calendar: calendar)[0]
        check(!plain.hasStages && SleepScore.make(plain) == nil, "no stages: no score")
        check(SleepScore.make(night)!.total < 100, "insufficient REM and excessive awake time")
        func scoredNight(rem: Int, asleep: Int, awake: Int) -> SleepNight {
            let start = at(4, 22)
            let remEnd = start.addingTimeInterval(Double(rem * 60))
            let awakeEnd = remEnd.addingTimeInterval(Double(awake * 60))
            let end = awakeEnd.addingTimeInterval(Double((asleep - rem) * 60))
            return SleepNights.nights([sample(start, remEnd, .rem), sample(remEnd, awakeEnd, .awake),
                                      sample(awakeEnd, end, .light)], now: now, calendar: calendar)[0]
        }
        let full = scoredNight(rem: 120, asleep: 420, awake: 29)
        check(SleepScore.make(full)?.total == 100, "all three exact requirements met")
        check(SleepScore.make(scoredNight(rem: 119, asleep: 420, awake: 29))!.total < 100, "REM below two hours cannot round to 100")
        check(SleepScore.make(scoredNight(rem: 120, asleep: 419, awake: 29))!.total < 100, "sleep below seven hours cannot round to 100")
        check(SleepScore.make(scoredNight(rem: 120, asleep: 420, awake: 30))!.total < 100, "30 minutes awake is not less than 30")
        let zeroREM = SleepNights.nights([sample(at(4, 23), at(5, 6), .light)], now: now, calendar: calendar)[0]
        let average = SleepScore.remAverage([night, full, zeroREM, plain])!
        check(average.count == 3 && average.seconds == 170 * 60 / 3, "REM average excludes missing stages but includes measured zero")
        check(SleepScore.remAverage([plain]) == nil, "no staged nights, no REM average")
        check(SleepScore.rating(0.95) == "Utmärkt" && SleepScore.rating(0.3) == "Svagt", "ratings")

        // The three goals behind the score, as the columns show them.
        let score = SleepScore.make(full)!
        check(score.factors.map(\.goal) == [.asleep, .rem, .awake] && score.factors.allSatisfy { $0.share >= 1 }, "three goals, all met")
        check(SleepScore.make(scoredNight(rem: 60, asleep: 420, awake: 60))!.factors.filter { $0.share >= 1 }.map(\.goal) == [.asleep], "only the time asleep")
        check(SleepScore.make(scoredNight(rem: 60, asleep: 420, awake: 60))!.total == 67, "a whole and two halves of three")
        check(SleepGoal.awake.share(29 * 60) == 1 && SleepGoal.awake.share(30 * 60) == 0.99 && SleepGoal.awake.share(0) == 1,
              "time awake: under the limit is all of it, at the limit it is not")
        check(SleepGoal.rem.seconds(plain) == nil && SleepGoal.asleep.seconds(plain) != nil, "no stages: REM unknown, time asleep known")

        // Months and the year: means of the nights, counted on the morning they end.
        func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }
        let half = SleepScore.make(scoredNight(rem: 60, asleep: 420, awake: 60))!
        let scores = [day(2026, 1, 1): score, day(2026, 3, 1): score, day(2026, 3, 31): half, day(2025, 12, 31): half]
        let year = SleepYear(2026, scores: scores, calendar: calendar)
        check(year.months.map(\.number) == Array(1...12), "twelve months")
        check(year.months[0].mean?.total == 100 && year.months[1].mean == nil, "January has a night, February none")
        let march = year.months[2].mean!
        check(march.nights == 2 && march.total == 83.5 && march.green == 1, "March: the mean of its two nights, one in green")
        check(march.shares[.rem] == 0.75 && march.seconds[.rem] == 90 * 60, "March: REM at three quarters, an hour and a half")
        check(year.mean?.nights == 3, "the night to New Year's Eve is last year's")
        check(SleepYear(2025, scores: scores, calendar: calendar).mean?.nights == 1, "and counts there")
        check(SleepMean([]) == nil, "no nights, no mean")

        print(failures == 0 ? "Sleep stage tests passed." : "\(failures) sleep stage test(s) failed.")
        exit(failures == 0 ? 0 : 1)
    }
}
