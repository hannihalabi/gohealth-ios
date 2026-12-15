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

        // Vilopuls: 40–70 is calm, the edges included.
        check([39, 40, 55, 70, 71].map(CalmPulse.isCalm) == [false, true, true, true, false], "the calm range")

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
        check(near(CalmPulse.hours(on: at(9, 12), night, calendar: calendar), 7), "the morning's seven hours")

        // A raised pulse counts nothing, and a reading holds for ten minutes at most.
        let day = [pulse(at(10, 9), 60), pulse(at(10, 10), 66), pulse(at(10, 10, 5), 95), pulse(at(10, 10, 10), 62)]
        check(near(CalmPulse.hours(on: at(10, 0), day, calendar: calendar), (10 + 5 + 1) / 60.0),
              "\(String(describing: CalmPulse.hours(on: at(10, 0), day, calendar: calendar)))")
        check(CalmPulse.hours(on: at(11, 0), day, calendar: calendar) == nil, "no readings, no value")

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

        // Nerver: only real playing time counts.
        var meter = ListeningMeter()
        check(meter.tick(clock: 100, media: 0, listening: true) == 0, "the first look starts the count")
        check(near(meter.tick(clock: 100.5, media: 0.5, listening: true), 0.5), "half a second played")
        check(near(meter.tick(clock: 101, media: 30, listening: true), 0.5), "skipping ahead adds only the clock's time")
        check(meter.tick(clock: 101.5, media: 2, listening: true) == 0, "skipping back adds nothing")
        check(near(meter.tick(clock: 102, media: 3, listening: true), 0.5), "twice the speed still counts real time")
        check(meter.tick(clock: 102.5, media: 3.5, listening: false) == 0, "muted or in the background adds nothing")
        check(meter.tick(clock: 103, media: 4, listening: true) == 0, "after a break the count starts again")
        check(near(meter.tick(clock: 3_603, media: 3_604, listening: true), ListeningMeter.longestStep),
              "a long gap counts two seconds at most")
        check(near(meter.tick(clock: 3_603.5, media: 3_604.49, listening: true), 0.5), "the clip a moment behind the clock")
        meter.reset()
        check(meter.tick(clock: 3_604, media: 3_605, listening: true) == 0, "a reset forgets the last look")

        var log = ListeningDays()
        log.add(400, at: at(14, 23, 59), calendar: calendar)
        log.add(1.5, at: at(15, 0, 0, 30), calendar: calendar)
        log.add(-5, at: at(15, 9), calendar: calendar)
        log.add(240, at: at(15, 9), calendar: calendar)
        check(ListeningDays.key(at(15, 9), calendar: calendar) == "2026-12-15", "the day's key")
        check(near(log.seconds(on: at(15, 18), calendar: calendar), 241.5), "\(log.seconds)")
        let minutes = log.minutes(calendar: calendar)
        check(minutes.count == 2 && minutes[0].date == at(14, 0) && near(minutes[0].value, 400 / 60.0)
              && near(minutes[1].value, 241.5 / 60), "\(minutes)")
        let coded = try! JSONDecoder().decode(ListeningDays.self, from: JSONEncoder().encode(log))
        check(coded == log, "kept as JSON")

        print("Recovery goal tests passed.")
    }
}
