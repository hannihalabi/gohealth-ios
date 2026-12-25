import Foundation
import simd

// Run from the repository root with scripts/run-tests.sh, group recovery-measures.
@main
enum RecoveryMeasuresTests {
    static func main() {
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 15))!
        func day(_ ago: Int) -> Date { calendar.date(byAdding: .day, value: -ago, to: calendar.startOfDay(for: now))! }
        /// A night with minutes of light, REM and deep sleep; without stages it is only "asleep".
        func night(_ ago: Int, _ light: Double, _ rem: Double, _ deep: Double, staged: Bool = true) -> SleepNight {
            var time = day(ago)
            let parts: [(SleepStage, Double)] = staged ? [(.light, light), (.deep, deep), (.rem, rem)] : [(.unspecified, light + rem + deep)]
            return SleepNight(wakeDay: day(ago), segments: parts.map { stage, minutes in
                let end = time.addingTimeInterval(minutes * 60)
                defer { time = end }
                return SleepSegment(start: time, end: end, stage: stage)
            }, source: "test")
        }

        // Sleep: the year so far, in the same nights as REMavg on Sömn; last year's nights do not count.
        let old = night(400, 60, 0, 0)
        let nights = [night(0, 240, 100, 80), night(1, 240, 100, 80), night(100, 300, 120, 90), night(200, 480, 0, 0, staged: false), old]
        let sleep = RecoveryValues.sleep(nights, now: now, calendar: calendar)
        check(sleep[.sleep]?.count == 4 && sleep[.sleep]!.value == (420 + 420 + 510 + 480) / 4.0 * 60, "all four nights this year: \(sleep[.sleep]!)")
        check(sleep[.sleep]?.state == .good && sleep[.sleep]?.week == 420 * 60, "over seven hours, and the week on its own")
        check(sleep[.rem]?.count == 3 && sleep[.rem]!.value == SleepScore.remAverage(Array(nights.prefix(4)))!.seconds, "the same REMavg as on Sömn")
        check(sleep[.rem]?.state == .good, "106 minutes of REM")
        let deep = sleep[.deep]!
        check(abs(deep.value - 250.0 / 3 * 60) < 1e-6 && deep.count == 3 && deep.state == .good, "deep sleep from nights with stages")
        check(abs(deep.share! - (80.0 / 420 * 2 + 90.0 / 510) / 3) < 1e-9, "and its share of the sleep")
        // Under the limits, and right at them: what is shown as the limit counts as reached.
        let short = RecoveryValues.sleep([night(3, 300, 60, 40)], now: now, calendar: calendar)
        check([.sleep, .rem, .deep].allSatisfy { short[$0]?.state == .low && short[$0]?.arrow == " ↓" }, "six hours forty with little REM and deep sleep")
        let edge = RecoveryValues.sleep([night(3, 262, 89.6, 68)], now: now, calendar: calendar)
        check([.sleep, .rem, .deep].allSatisfy { edge[$0]?.state == .good }, "just at the limits: \(edge)")
        check(RecoveryValues.sleep([old], now: now, calendar: calendar).isEmpty, "nothing this year")
        let plain = RecoveryValues.sleep([night(2, 450, 0, 0, staged: false)], now: now, calendar: calendar)
        check(plain[.sleep] != nil && plain[.rem] == nil && plain[.deep] == nil, "no stages, no REM or deep sleep")
        let january = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))!
        check(RecoveryValues.sleep(nights, now: january, calendar: calendar).isEmpty, "a new year starts over")

        // The body: seven days against the thirty before them.
        func days(_ recent: Double, _ before: (Int) -> Double) -> [Date: Double] {
            Dictionary(uniqueKeysWithValues: (0..<37).map { (day($0), $0 < 7 ? recent : before($0)) })
        }
        func body(_ measure: RecoveryMeasure, _ values: [Date: Double]) -> RecoveryValue? {
            RecoveryValues.body(measure, values, now: now, calendar: calendar)
        }
        // A standard deviation of about 5: half of it is the limit.
        let wide = { (ago: Int) in ago % 2 == 0 ? 45.0 : 55.0 }
        check(body(.hrv, days(50, wide))?.normal == 50 && body(.hrv, days(50, wide))?.count == 7, "seven days against the normal")
        check(body(.hrv, days(48, wide))?.state == .good && body(.hrv, days(47, wide))?.state == .low, "HRV clearly under the normal")
        check(body(.hrv, days(80, wide))?.state == .good, "a high HRV is not off")
        check(body(.restingPulse, days(52, wide))?.state == .good && body(.restingPulse, days(53, wide))?.state == .high, "a higher resting pulse")
        check(body(.restingPulse, days(40, wide))?.state == .good, "a low resting pulse is not off")
        check(body(.restingPulse, days(52, { _ in 50 }))?.state == .good && body(.restingPulse, days(52.5, { _ in 50 }))?.state == .high, "at least two beats")
        check(body(.restingPulse, days(53, { _ in 50 })).map(RecoveryMeasure.restingPulse.status) == "53 slag/min ↑", "an arrow with it")
        // New to the app, or without the watch.
        check(body(.hrv, [day(0): 50, day(1): 52])?.state == .unknown, "nothing to compare with yet")
        check(body(.hrv, [day(0): 50, day(9): 60, day(10): 60, day(11): 60, day(12): 60])?.state == .unknown, "one day is not a week")
        check(body(.hrv, [day(7): 50, day(8): 52]) == nil && body(.hrv, [:]) == nil, "nothing in the last seven days")

        // LPₘ: whole days in minutes, today left out.
        let calm = RecoveryValues.calm([day(0): 1, day(1): 12, day(7): 13, day(8): 2], now: now, calendar: calendar)!
        check(calm.value == 750 && calm.count == 2 && calm.state == .good, "two whole days: \(calm)")
        check(RecoveryValues.calm([day(1): 11.9], now: now, calendar: calendar)?.state == .low, "under twelve hours")
        check(RecoveryValues.calm([day(0): 9], now: now, calendar: calendar) == nil, "only today")

        // BDNF: the arrow rises at ten HPₘ, is level under it and says nothing without a pulse.
        func bdnf(_ minutes: Double?) -> RecoveryValue? { RecoveryValues.bdnf(pulseMinutes: minutes) }
        check(bdnf(10)?.state == .good && bdnf(10).map(RecoveryMeasure.bdnf.status) == "↑ stiger", "today's HPₘ reached")
        check(bdnf(9.9)?.state == .unknown && bdnf(9.9).map(RecoveryMeasure.bdnf.status) == "→ 9 av 10 HPₘ", "not quite there")
        check(bdnf(nil) == nil && bdnf(0)?.state == .unknown, "no pulse is not zero minutes")

        // Six labels; LPₘ stands in for HRV only when there is none.
        let hrv = body(.hrv, days(50, wide))!
        check(RecoveryMeasure.shown([.hrv: hrv, .calm: calm]).last == .hrv && RecoveryMeasure.shown([.calm: calm]).last == .calm, "LPₘ in HRV's place")
        check(RecoveryMeasure.shown([:]).last == .hrv && RecoveryMeasure.shown([:]).count == 6, "six labels without any values")
        check(RecoveryMeasure.sleep.format(432 * 60) == "7 t 12 min" && RecoveryMeasure.hrv.format(51.6) == "52 ms"
              && RecoveryMeasure.restingPulse.format(56.4) == "56 slag/min" && RecoveryMeasure.restingPulse.title == "Nattpuls" && RecoveryMeasure.calm.format(750) == "750 min", "in words")
        check(RecoveryMeasure.hrv.goal(hrv) == "Ditt normala: 50 ms" && RecoveryMeasure.deep.goal(deep).hasSuffix("19 %"), "and what it is judged against")

        // The picture: the parts inside the head, dots for each, and labels that do not overlap.
        let model = RecoveryModel()
        func inside(_ p: SIMD3<Float>) -> Bool { BrainModel.head.contains { $0.contains(p) } }
        check(model.points.filter { $0.part == .core }.allSatisfy { inside($0.position) }, "the deep parts stay inside the head")
        for measure in RecoveryMeasure.allCases {
            check(measure.anchors.allSatisfy(inside), "\(measure.title)'s label points inside the head")
            check(model.points.filter { $0.place == measure.place }.count >= 100, "\(measure.title) has dots")
        }
        let size = CGSize(width: 342, height: 300)
        func camera(_ pose: HologramPose) -> HologramCamera {
            HologramCamera(size: size, height: BrainCrop.head.height, distance: 7.5, pose: pose, pitch: 0.14)
        }
        let resting = camera(BrainCrop.head.resting)
        for point in model.points where point.position.y > BrainCrop.head.bottom {
            let (on, _) = resting.project(point.position)
            check(on.x >= 0 && on.x <= size.width && on.y >= 0, "at rest the head fits: \(on)")
        }
        for side in [true, false] {
            let measures = RecoveryMeasure.shown([.hrv: hrv]).filter { $0.isSleep == side }.sorted { $0.height < $1.height }
            check(zip(measures, measures.dropFirst()).allSatisfy { ($1.height - $0.height) * size.height > 44 }, "room between the labels")
            let targets = measures.map { resting.project($0.anchors[0]).0.y }
            check(zip(targets, targets.dropFirst()).allSatisfy { $1 - $0 > 12 }, "the lines keep the labels' order: \(targets)")
        }
        // The gauge in the corner, 62 points high, stays clear of the first label under it.
        check(RecoveryMeasure.bdnf.height * size.height - 17 > 70, "room for the gauge")
        for measure in RecoveryMeasure.allCases {
            let seen = camera(measure.pose), points = measure.anchors.map { seen.project($0).0 }
            let middle = CGPoint(x: points.map(\.x).reduce(0, +) / CGFloat(points.count), y: points.map(\.y).reduce(0, +) / CGFloat(points.count))
            check(abs(middle.x - size.width / 2) < 50 && abs(middle.y - size.height / 2) < 60 && measure.pose.zoom > 1.3, "\(measure.title) in the middle: \(middle)")
            check(points.contains { seen.visibility($0) == 1 }, "\(measure.title) shows")
        }
        print("Recovery measures tests passed: \(model.points.count) points.")
    }
}
