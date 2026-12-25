import Foundation

// Run with swiftc -parse-as-library GoHealth/PulseMinutes.swift GoHealth/SleepNights.swift GoHealth/SleepStages.swift \
//   GoHealth/RestingPulse.swift Tests/RestingPulseTests.swift -o /tmp/resting-pulse-tests

@main
enum RestingPulseTests {
    static var failures = 0

    static func check(_ condition: Bool, _ label: String) {
        if !condition { failures += 1; print("FAILED: \(label)") }
    }

    static func near(_ value: Double?, _ expected: Double, _ tolerance: Double = 0.05) -> Bool {
        value.map { abs($0 - expected) <= tolerance } ?? false
    }

    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        func night(_ day: Int, _ parts: [(Date, Date, SleepStage)]) -> SleepNight {
            SleepNight(wakeDay: at(day, 0), segments: parts.map { SleepSegment(start: $0.0, end: $0.1, stage: $0.2) }, source: "Test")
        }
        /// A reading every `step` minutes from `start` to `end`.
        func readings(_ start: Date, _ end: Date, step: Double = 2, _ bpm: (Date) -> Double) -> [PulseSample] {
            stride(from: 0, to: end.timeIntervalSince(start), by: step * 60).map {
                let date = start.addingTimeInterval($0)
                return PulseSample(date: date, bpm: bpm(date))
            }
        }
        func log(_ samples: [PulseSample], _ nights: [SleepNight], now: Date) -> RestingPulseDays {
            RestingPulseLog.make(newestFirst: samples.sorted { $0.date > $1.date }, nights: nights, now: now, lookback: 20,
                                 calendar: calendar, date: \.date, bpm: \.bpm)
        }

        check(RestingPulse.night.title == "Nattpuls" && RestingPulse.day.title == "Dagspuls", "the names")

        // Asleep 23–07 with half an hour awake at three, awake the next day with a calm half hour at 20.
        let nights = [night(10, [(at(9, 23), at(10, 3), .light), (at(10, 3), at(10, 3, 30), .awake), (at(10, 3, 30), at(10, 7), .deep)]),
                      night(11, [(at(10, 23), at(11, 7), .light)])]
        func pulse(_ date: Date) -> Double {
            if date >= at(10, 3) && date < at(10, 3, 30) { return 90 }
            if date >= at(10, 23) || date < at(10, 7) { return date < at(10, 3) ? 54 : 50 }
            return date >= at(10, 20) && date < at(10, 20, 30) ? 58 : 75
        }
        let samples = readings(at(9, 23), at(11, 7), pulse)
        let both = log(samples, nights, now: at(11, 7, 30))
        // Four hours at 54 and three and a half at 50; the wakeful half hour is not sleep.
        check(near(both.night[at(10, 0)], (4 * 54 + 3.5 * 50) / 7.5), "asleep only: \(String(describing: both.night[at(10, 0)]))")
        check(near(both.day[at(10, 0)], 58), "the calmest half hour awake, not asleep: \(String(describing: both.day[at(10, 0)]))")
        check(both.day[at(11, 0)] == nil, "half an hour into the day is too early")
        check(both.night[at(9, 0)] == nil && both.day[at(8, 0)] == nil, "nothing without a measurement")

        // How often the watch measures does not matter: every quarter of an hour gives the same.
        let sparse = log(readings(at(9, 23), at(11, 7), step: 15, pulse), nights, now: at(11, 7, 30))
        check(near(sparse.night[at(10, 0)], both.night[at(10, 0)]!, 0.4), "a sparse night: \(String(describing: sparse.night[at(10, 0)]))")
        check(sparse.day[at(10, 0)].map { $0 >= 58 && $0 < 66 } == true, "a sparse day: \(String(describing: sparse.day[at(10, 0)]))")
        // A burst of readings in one wakeful-looking minute does not pull the night's mean.
        let burst = samples + (0..<50).map { PulseSample(date: at(10, 2).addingTimeInterval(Double($0) + 1), bpm: 80) }
        check(near(log(burst, nights, now: at(11, 7, 30)).night[at(10, 0)], both.night[at(10, 0)]!, 0.2), "time weighs, not the number of readings")

        // A nap is not the night, and its low pulse is not the day's.
        let nap = [night(10, [(at(9, 14), at(9, 15), .light), (at(9, 23), at(10, 7), .light)]), night(9, [(at(8, 23), at(9, 7), .light)])]
        check(nap[0].mainSleep.count == 1 && nap[0].mainSleep[0].start == at(9, 23), "the night begins at 23, not with the nap")
        let napping = log(readings(at(9, 7), at(10, 7)) { $0 >= at(9, 14) && $0 < at(9, 15) ? 44 : $0 < at(9, 23) ? 70 : 52 }, nap, now: at(10, 8))
        check(near(napping.day[at(9, 0)], 70) && near(napping.night[at(10, 0)], 52), "a nap counts for neither")
        check(night(10, [(at(9, 23), at(10, 1), .deep), (at(10, 0, 30), at(10, 2), .rem), (at(10, 2, 30), at(10, 7), .light)]).mainSleep
              == [DateInterval(start: at(9, 23), end: at(10, 2)), DateInterval(start: at(10, 2, 30), end: at(10, 7))], "overlaps join, short gaps stay")
        check(night(10, [(at(9, 23), at(10, 7), .awake)]).mainSleep.isEmpty, "no sleep, no night")

        // Without a recorded night only 9–21 counts, so an unrecorded sleep is not taken for a calm day.
        let unrecorded = log(readings(at(10, 0), at(11, 0)) { $0 < at(10, 8) || $0 >= at(10, 22) ? 48 : 72 }, [], now: at(12, 12))
        check(near(unrecorded.day[at(10, 0)], 72) && unrecorded.night.isEmpty, "the watch did not record the sleep")

        // Too little to say anything: a watch worn for an hour, a few readings asleep, broken values.
        check(log(readings(at(10, 12), at(10, 13)) { _ in 60 }, [], now: at(11, 12)).day.isEmpty, "an hour is not a day")
        check(near(log(readings(at(11, 9), at(11, 10, 30)) { _ in 60 }, [], now: at(11, 10, 30)).day[at(11, 0)], 60), "but enough for today so far")
        check(log(readings(at(10, 2), at(10, 2, 8)) { _ in 50 }, nights, now: at(11, 8)).night.isEmpty, "four readings are not a night")
        check(log(readings(at(9, 23), at(10, 7)) { _ in 0 }, nights, now: at(11, 8)).night.isEmpty, "a pulse of zero is no pulse")
        check(log(readings(at(10, 9), at(10, 21), step: 60) { _ in 60 }, [], now: at(11, 12)).day.isEmpty, "one reading an hour has no calm half hour")

        // The latest and the normal.
        var days = RestingPulseDays()
        for number in 1...9 { days.night[at(number, 0)] = Double(50 + number % 2) }
        days.night[at(10, 0)] = 61
        check(days.latest(.night, now: at(10, 9), calendar: calendar)?.value == 61, "this morning's")
        check(days.latest(.night, now: at(11, 9), calendar: calendar)?.day == at(10, 0), "or yesterday's")
        check(days.latest(.night, now: at(12, 9), calendar: calendar) == nil && days.latest(.day, now: at(10, 9), calendar: calendar) == nil, "never older")
        days.day = [at(9, 0): 61, at(10, 0): 68]
        check(days.finishedDays(now: at(10, 9), calendar: calendar) == [at(9, 0): 61], "a day under way is not compared with whole days")
        check(days.finishedDays(now: at(11, 0), calendar: calendar).count == 2, "at midnight it is over")
        days.day = [:]
        check(near(days.normal(.night, before: at(10, 0), calendar: calendar), 455.0 / 9), "the normal is from the days before")
        check(days.normal(.night, before: at(4, 0), calendar: calendar) == nil, "three days are no normal")

        // A year of readings every two minutes is quick enough for a page to ask for.
        let year = (0..<262_800).map { PulseSample(date: at(20, 12).addingTimeInterval(Double(-$0) * 120), bpm: 60 + Double($0 % 7)) }
        let clock = Date()
        let many = RestingPulseLog.make(newestFirst: year, nights: [], now: at(20, 12), calendar: calendar, date: \.date, bpm: \.bpm)
        check(many.day.count > 360 && Date().timeIntervalSince(clock) < 5, "a whole year")

        if failures > 0 { print("\(failures) failed"); exit(1) }
        print("Resting pulse tests passed: Nattpuls asleep, Dagspuls awake, naps, sparse watches and missing nights.")
    }
}
