import Foundation

// Run from the repository root with
// swiftc -parse-as-library GoHealth/PulseMinutes.swift GoHealth/RecoveryGoals.swift Tests/RecoveryGoalsTests.swift
@main
enum RecoveryGoalsTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Double = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
                .addingTimeInterval(second)
        }
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.001) -> Bool { a.map { abs($0 - b) < tolerance } ?? false }
        func pulse(_ date: Date, _ bpm: Double) -> PulseSample { PulseSample(date: date, bpm: bpm) }

        // The day's sum: what is not measured is left out, what is measured and not done counts as it is.
        check(RecoveryGoalSum([0.8, 0, 1.2, nil]) == RecoveryGoalSum([0.8, 0, 1.2]), "a goal without a measurement is left out")
        let sum = RecoveryGoalSum([0.8, 0, 1.2, nil])
        check(near(sum.share, 0.6) && sum.reached == 1 && sum.measured == 3, "\(sum)")
        check(near(RecoveryGoalSum([1, 1.4, 2, nil]).share, 1), "all that is measured reached is 100 %")
        check(RecoveryGoalSum([nil, nil]).share == nil, "nothing measured, no number")

        // The month and the year: a day has the same number as Dagens mål had, and the points add up to the average.
        let full = RecoveryResult(date: at(1, 0), shares: [0.8, 0, 1.2, nil])!, poor = RecoveryResult(date: at(2, 0), shares: [nil, 0.5, nil, nil])!
        check(near(full.score, 60) && near(poor.score, 50), "the day's number")
        check(RecoveryResult(date: at(3, 0), shares: [nil, nil, nil, nil]) == nil, "nothing measured, no day")
        let mean = RecoveryResult.mean([full, poor])!
        check(near(mean.total, 55) && near(mean.points.reduce(0, +), 55), "the points add up to the average")
        check(near(mean.points[1], 25) && near(mean.points[2], 100.0 / 6) && mean.points[3] == 0, "each goal's part of it")
        check(near(RecoveryResult.average(1, [full, poor]), 0.25) && near(RecoveryResult.average(2, [full, poor]), 1), "over the days it was measured, at most 1")
        check(RecoveryResult.average(3, [full, poor]) == nil && RecoveryResult.mean([]) == nil, "never measured, no number")

        // LPₘ: fixed inclusive range, twelve hours per calendar day.
        check([39, 40, 55, 70, 71].map(CalmPulse.range.contains) == [false, true, true, true, false], "the calm range")
        check(CalmPulse.goal == 12 && CalmPulse.goalMinutes == 720, "twelve hours, shown as 720 minutes")
        var twelve: [PulseSample] = []
        for i in 0..<145 {
            let time = at(9, 0).addingTimeInterval(Double(i * 300))
            let bpm: Double = i == 144 ? 71 : (i % 2 == 0 ? 40 : 70)
            twelve.append(pulse(time, bpm))
        }
        check(CalmPulse.days(twelve, calendar: calendar)[at(9, 0)] == 12, "twelve hours at the inclusive boundaries")
        let high = [pulse(at(9, 0), 71), pulse(at(9, 0, 5), 39)]
        check(near(CalmPulse.days(high, calendar: calendar)[at(9, 0)], 0), "out of range")

        // A night every five minutes at 52 from 23:00 to 07:00: eight calm hours, split at midnight.
        var night: [PulseSample] = []
        var time = at(8, 23)
        while time < at(9, 7) {
            night.append(pulse(time, 52))
            time = time.addingTimeInterval(300)
        }
        night.append(pulse(at(9, 7), 84))
        let nights = CalmPulse.days(night.reversed(), calendar: calendar)
        check(near(nights[at(8, 0)], 1) && near(nights[at(9, 0)], 7), "\(nights)")
        check(near(CalmPulse.days(night, calendar: calendar)[at(9, 0)], 7), "the morning's seven hours")

        // A raised pulse counts nothing, and a reading holds for ten minutes at most.
        let day = [pulse(at(10, 9), 60), pulse(at(10, 10), 66), pulse(at(10, 10, 5), 95), pulse(at(10, 10, 10), 62)]
        check(near(CalmPulse.days(day, calendar: calendar)[at(10, 0)], (10 + 5 + 1) / 60.0),
              "\(String(describing: CalmPulse.days(day, calendar: calendar)[at(10, 0)]))")
        check(CalmPulse.days(day, calendar: calendar)[at(11, 0)] == nil, "no readings, no value")

        // HRV: the mean per day, and a goal from the days before.
        let samples: [(date: Date, value: Double)] = [(at(1, 7), 50), (at(1, 22), 60), (at(2, 7), 40), (at(3, 7), 60),
                                                      (at(4, 7), 50), (at(5, 7), 0)]
        let hrv = HRVGoal.days(samples, calendar: calendar)
        check(hrv.count == 4 && near(hrv[at(1, 0)], 55), "\(hrv)")
        // 55, 40, 60, 50: a mean of 51,25 and a standard deviation of 8,54; half of it off gives 46,98.
        check(near(HRVGoal.target(before: at(5, 0), hrv, calendar: calendar), 46.98, 0.01),
              "\(String(describing: HRVGoal.target(before: at(5, 0), hrv, calendar: calendar)))")
        check(HRVGoal.target(before: at(5, 0), hrv.filter { $0.key != at(4, 0) }, calendar: calendar) == nil,
              "four days at least")
        // Only the 30 days before count once there are four of them.
        let later = calendar.date(byAdding: .day, value: 34, to: at(1, 0))!
        var month = hrv
        for back in 1...4 { month[calendar.date(byAdding: .day, value: -back, to: later)!] = 70 }
        check(near(HRVGoal.target(before: later, month, calendar: calendar), 70), "the last 30 days")

        // Grounding: only real playing time counts.
        var meter = ListeningMeter()
        check(meter.tick(clock: 100, media: 0, listening: true) == 0, "the first look starts the count")
        check(meter.heard == nil, "nothing heard before two looks")
        check(near(meter.tick(clock: 100.5, media: 0.5, listening: true), 0.5), "half a second played")
        check(meter.heard == 0...0.5, "the stretch heard")
        check(near(meter.tick(clock: 101, media: 30, listening: true), 0.5), "skipping ahead adds only the clock's time")
        check(meter.heard == nil, "a skip is not heard")
        check(meter.tick(clock: 101.5, media: 2, listening: true) == 0, "skipping back adds nothing")
        check(near(meter.tick(clock: 102, media: 3, listening: true), 0.5), "twice the speed still counts real time")
        check(meter.heard == nil, "twice the speed is not heard")
        check(meter.tick(clock: 102.5, media: 3.5, listening: false) == 0, "muted or in the background adds nothing")
        check(meter.tick(clock: 103, media: 4, listening: true) == 0, "after a break the count starts again")
        check(near(meter.tick(clock: 3_603, media: 3_604, listening: true), ListeningMeter.longestStep),
              "a long gap counts two seconds at most")
        check(meter.heard == nil, "nor is a long gap")
        check(near(meter.tick(clock: 3_603.5, media: 3_604.49, listening: true), 0.5), "the clip a moment behind the clock")
        _ = meter.tick(clock: 3_604, media: 3_604.5, listening: true)
        check(meter.heard == 3_604.49...3_604.5, "the clip a moment behind is heard")
        meter.reset()
        check(meter.heard == nil, "a reset forgets what was heard")
        check(meter.tick(clock: 3_604, media: 3_605, listening: true) == 0, "a reset forgets the last look")

        var log = ListeningDays()
        log.add(400, at: at(14, 23, 59), calendar: calendar)
        log.add(1.5, at: at(15, 0, 0, 30), calendar: calendar)
        log.add(-5, at: at(15, 9), calendar: calendar)
        log.add(240, at: at(15, 9), calendar: calendar)
        check(ListeningDays.key(at(15, 9), calendar: calendar) == "2026-12-15", "the day's key")
        check(near(log.seconds(on: at(15, 18), calendar: calendar), 241.5), "\(log.seconds)")
        let old = log.days(calendar: calendar)
        check(old.count == 2 && old[0].date == at(14, 0) && near(old[0].value, 400 / 600.0)
              && near(old[1].value, 241.5 / 600), "\(old)")
        let coded = try! JSONDecoder().decode(ListeningDays.self, from: JSONEncoder().encode(log))
        check(coded == log, "kept as JSON")

        // Grounding: a chapter heard from start to end. Two short chapters of 100 and 200 seconds.
        let short = [GroundingChapter(number: 1, title: "Ett", original: "One", duration: 100),
                     GroundingChapter(number: 2, title: "Två", original: "Two", duration: 200)]
        check(short[0].id == "kapitel-01" && short[1].file == "grounding-02", "ids and files")
        check(GroundingChapter.all.map(\.number) == Array(1...9), "nine chapters in order")
        check(GroundingChapter.all.allSatisfy { $0.duration > 200 && $0.duration < 600 }, "the chapters' lengths")
        // Days before the chapters count their minutes against the ten of then.
        check(near(log.value(on: at(15, 9), calendar: calendar, chapters: short), 241.5 / 600), "an old day")
        check(near(log.value(on: at(14, 9), calendar: calendar, chapters: short), 400 / 600.0), "another old day")
        var days = ListeningDays(seconds: ["2026-12-13": 1200])
        check(days.value(on: at(13, 9), calendar: calendar, chapters: short) == 1, "at most the goal from then")
        check(GroundingChapter.next(days, now: at(16, 9), calendar: calendar, chapters: short) == short[0],
              "the first chapter to begin with")

        // The reach grows only by listening on from what was heard.
        days.hear("kapitel-01", 0...0.5, at: at(16, 9), calendar: calendar)
        days.hear("kapitel-01", 0.5...30, at: at(16, 9), calendar: calendar)
        check(near(days.reach("kapitel-01", on: at(16, 10), calendar: calendar), 30), "heard on to 30 s")
        days.hear("kapitel-01", 36...40, at: at(16, 9), calendar: calendar)
        check(near(days.reach("kapitel-01", on: at(16, 9), calendar: calendar), 30), "a jump past the gap is not heard")
        days.hear("kapitel-01", 34...35, at: at(16, 9), calendar: calendar)
        check(near(days.reach("kapitel-01", on: at(16, 9), calendar: calendar), 35), "a late look carries on")
        days.hear("kapitel-01", 10...20, at: at(16, 9), calendar: calendar)
        check(near(days.reach("kapitel-01", on: at(16, 9), calendar: calendar), 35), "listening again adds nothing")
        check(near(days.value(on: at(16, 9), calendar: calendar, chapters: short), 0.35), "35 % of the goal")
        days.hear("kapitel-02", 0...50, at: at(16, 9), calendar: calendar)
        check(near(days.value(on: at(16, 9), calendar: calendar, chapters: short), 0.35), "the furthest chapter counts")
        check(GroundingChapter.next(days, now: at(16, 9), calendar: calendar, chapters: short) == short[0],
              "the chapter furthest begun today")
        check(days.reach("kapitel-01", on: at(17, 9), calendar: calendar) == 0, "each day from the start")
        check(GroundingChapter.next(days, now: at(17, 9), calendar: calendar, chapters: short) == short[0],
              "a chapter begun yesterday from the start")

        // To within three seconds of the end is the whole chapter, and the goal.
        days.hear("kapitel-01", 35...96, at: at(16, 9), calendar: calendar)
        check(near(days.value(on: at(16, 9), calendar: calendar, chapters: short), 0.96), "not quite to the end")
        days.hear("kapitel-01", 96...97.2, at: at(16, 9), calendar: calendar)
        check(near(days.value(on: at(16, 9), calendar: calendar, chapters: short), 1.25), "one whole and a quarter")
        check(days.finished(on: at(16, 9), calendar: calendar, chapters: short) == [short[0]], "the finished chapter")
        check(GroundingChapter.next(days, now: at(16, 21), calendar: calendar, chapters: short) == short[1],
              "the chapter begun after the finished one")
        check(GroundingChapter.next(days, now: at(17, 9), calendar: calendar, chapters: short) == short[1],
              "the day after, the next chapter")
        days.hear("kapitel-02", 0...199, at: at(17, 9), calendar: calendar)
        check(GroundingChapter.next(days, now: at(18, 9), calendar: calendar, chapters: short) == short[0],
              "from the first again after the last")
        let listened = days.days(calendar: calendar, chapters: short)
        check(listened.map(\.date) == [at(13, 0), at(16, 0), at(17, 0)] && near(listened[2].value, 1), "\(listened)")

        // What was saved before the chapters still reads, and the reach is kept.
        let saved = try! JSONDecoder().decode(ListeningDays.self, from: Data(#"{"seconds":{"2026-12-14":400}}"#.utf8))
        check(saved.seconds(on: at(14, 9), calendar: calendar) == 400 && saved.reach.isEmpty, "the old format")
        check(try! JSONDecoder().decode(ListeningDays.self, from: JSONEncoder().encode(days)) == days, "the reach as JSON")

        print("Recovery goal tests passed.")
    }
}
