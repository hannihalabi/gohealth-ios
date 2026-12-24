import Foundation

// Run from the repository root with swiftc -parse-as-library GoHealth/SleepNights.swift GoHealth/SleepStages.swift
// GoHealth/RemSleep.swift Tests/RemSleepTests.swift
@main
enum RemSleepTests {
    static func main() {
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        let start = Date(timeIntervalSinceReferenceDate: 0)
        /// Stages with their minutes, one after the other.
        func night(_ parts: [(SleepStage, Double)]) -> SleepNight {
            var time = start
            return SleepNight(wakeDay: start, segments: parts.map { stage, minutes in
                let end = time.addingTimeInterval(minutes * 60)
                defer { time = end }
                return SleepSegment(start: time, end: end, stage: stage)
            }, source: "test")
        }

        // Seven hours with 105 minutes of REM in five periods, the last one 40 minutes.
        let good = night([(.light, 60), (.rem, 5), (.deep, 80), (.rem, 10), (.light, 60), (.rem, 20), (.light, 60), (.rem, 30), (.light, 55), (.rem, 40)])
        let rem = RemSleep(good)!
        check(rem.seconds == 105 * 60 && rem.periods == 5 && rem.longest == 40 * 60 && rem.nights == 1, "\(rem)")
        check(abs(rem.share - 0.25) < 1e-9 && RemMark.share.text(rem) == "25 %", "a quarter of the sleep")
        check(RemSleep.periods(good) == [5, 10, 20, 30, 40].map { $0 * 60 }, "the periods in order")
        check(RemMark.allCases.allSatisfy { $0.progress(rem) == 1 }, "all of it reached")

        // A short awakening breaks the longest REM but not the period; a long break makes two.
        let broken = RemSleep(night([(.light, 200), (.rem, 20), (.awake, 3), (.rem, 15), (.light, 14), (.rem, 5), (.light, 15), (.rem, 10)]))!
        check(broken.periods == 2 && broken.longest == 20 * 60, "\(broken)")
        check(abs(RemMark.longest.progress(broken) - 20.0 / 30) < 1e-9 && RemMark.periods.progress(broken) == 0.5, "part of the way")
        let flicker = RemSleep(night([(.light, 200), (.rem, 20), (.light, 0.5), (.rem, 15)]))!
        check(flicker.longest == 35 * 60, "half a minute between is no break")

        // The share by the number shown: 20.6 % says 21 and is reached; far too much is not.
        func share(_ rem: Double, of asleep: Double) -> Double { RemMark.share.progress(RemSleep(night([(.light, asleep - rem), (.rem, rem)]))!) }
        check(share(20.6, of: 100) == 1 && share(20.4, of: 100) < 1 && share(30, of: 100) == 1, "from 21 %")
        check(share(41, of: 100) < 1, "more is not always better")

        // Without stages there is nothing to say, and such a night does not count in the average. A night with stages but no REM does.
        let plain = night([(.unspecified, 420)]), none = night([(.light, 300), (.deep, 120)])
        check(RemSleep(plain) == nil && RemSleep(mean: [plain]) == nil && RemSleep(mean: []) == nil, "no stages")
        check(RemSleep(none)!.seconds == 0 && RemSleep(none)!.periods == 0 && RemMark.longest.progress(RemSleep(none)!) == 0, "no REM")
        let mean = RemSleep(mean: [good, plain, none])!
        check(mean.nights == 2 && mean.seconds == 52.5 * 60 && mean.periods == 2.5 && mean.longest == 20 * 60, "\(mean)")
        check(RemMark.periods.text(mean) == "2,5" && RemMark.periods.text(rem) == "5" && RemMark.longest.text(mean) == "20 min", "in Swedish")
        check(mean.seconds == SleepScore.remAverage([good, plain, none])!.seconds, "the same REMavg as in Alla nätter")

        // The least and the goal are the 21 and 30 % of seven hours, to the nearest half hour.
        check(abs(RemSleep.least - 0.21 * 7 * 3600) < 15 * 60 && abs(RemSleep.goal - 0.30 * 7 * 3600) < 15 * 60, "from the recommendations")
        print("REM sleep tests passed.")
    }
}
