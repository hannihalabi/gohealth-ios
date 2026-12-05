import Foundation

// Run with swiftc GoHealth/SleepNights.swift GoHealth/SleepStages.swift Tests/SleepStagesTests.swift -o /tmp/sleep-stages-tests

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

        // Without stages only time, awake and regularity count.
        let plain = SleepNights.nights(iphone, now: now, calendar: calendar)[0]
        check(!plain.hasStages, "the iPhone night has no stages")
        let plainScore = SleepScore.make(plain, earlier: [], calendar: calendar)!
        check(plainScore.factors.map(\.title) == ["Sömntid", "Vaken tid"], "no stage factors, no regularity without history")
        check(plainScore.total == 100, "8.5 hours unbroken scores full")

        // A night from earlier sets what is usual: same bedtime, full regularity.
        let earlier = SleepNights.nights([sample(at(3, 23, 45), at(4, 7, 0), .light)], now: now, calendar: calendar)
        let score = SleepScore.make(night, earlier: earlier, calendar: calendar)!
        check(score.factors.map(\.title) == ["Sömntid", "Djupsömn", "REM", "Vaken tid", "Regelbundenhet"], "all five factors")
        check(score.factors.last!.share == 1, "five minutes from usual is regular")
        check((0...100).contains(score.total), "score in range")
        check(SleepScore.rating(0.95) == "Utmärkt" && SleepScore.rating(0.3) == "Svagt", "ratings")

        // Short nights score low, never below zero.
        let short = SleepNights.nights([sample(at(5, 3, 0), at(5, 6, 0), .light)], now: now, calendar: calendar)[0]
        check(SleepScore.make(short, earlier: [], calendar: calendar)!.factors[0].share == 0, "three hours gives no time points")

        print(failures == 0 ? "Sleep stage tests passed." : "\(failures) sleep stage test(s) failed.")
        exit(failures == 0 ? 0 : 1)
    }
}
