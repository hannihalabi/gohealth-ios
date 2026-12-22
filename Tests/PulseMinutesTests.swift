import Foundation

// Run from the repository root with swiftc -parse-as-library GoHealth/PulseMinutes.swift Tests/PulseMinutesTests.swift
@main
enum PulseMinutesTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.001 } ?? false }
        func pulse(_ date: Date, _ bpm: Double) -> PulseSample { PulseSample(date: date, bpm: bpm) }

        // Without an age, 40: a maximum of 180, zones from 90, 108, 126, 144 and 162.
        let zones = PulseZones(age: nil)
        check(zones.maximum == 180 && PulseZones(age: 36).maximum == 184 && PulseZones(age: 5).maximum == 205,
              "220 minus the age, 15 at the youngest")
        check([89, 90, 107, 108, 126, 143, 144, 162].map(zones.zone) == [0, 1, 1, 2, 3, 3, 4, 5], "zone edges")
        check(zones.weight(130) == 0 && zones.weight(131) == 1 && zones.weight(190) == 1 && PulseZones(age: 70).weight(131) == 1,
              "a minute over 130 counts once, whatever the age")
        check(PulseZones.goal == 10, "ten minutes a day to begin with")
        check(near(zones.floor(of: 2), 108) && near(zones.floor(of: 4), 144), "zone floors")

        // Two minutes at 120, two at 150 and one at rest: only the two over 130 count.
        let run = [pulse(at(9, 10), 120), pulse(at(9, 10, 2), 150), pulse(at(9, 10, 4), 70)]
        let scored = PulseMinutesLog.score(run, until: at(9, 10, 5), zones: zones)
        check(near(scored.pulseMinutes, 2), "\(scored.pulseMinutes)")
        check(near(scored.zoneMinutes[2], 2) && near(scored.zoneMinutes[4], 2) && scored.zoneMinutes[1] == nil,
              "\(scored.zoneMinutes)")

        // An hour without readings is not an hour at 140: a reading holds for ten minutes at most.
        let gap = PulseMinutesLog.score([pulse(at(9, 12), 140), pulse(at(9, 13), 60)], zones: zones)
        check(near(gap.pulseMinutes, 10) && near(gap.zoneMinutes[3], 10), "\(gap)")

        // A reading counts on its own day, also the minutes after midnight it holds for.
        let late = [pulse(at(8, 23, 58), 150), pulse(at(9, 0, 4), 80), pulse(at(9, 7), 110), pulse(at(9, 7, 3), 60)]
        let days = PulseMinutesLog.days(late.reversed(), zones: zones, calendar: calendar)
        check(near(days[at(8, 0)], 6) && near(days[at(9, 0)], 0), "\(days)")
        // A whole history newest first, in one pass: each day the same as when it is counted alone.
        let weekLong = (0..<900).map { index in pulse(at(9, 23).addingTimeInterval(Double(-index) * 487), 90 + Double(index * 37 % 80)) }
        let whole = PulseMinutesLog.days(newestFirst: weekLong, zones: zones, calendar: calendar) { $0 }
        check(whole.count >= 5 && whole.allSatisfy { day, minutes in
            near(PulseMinutesLog.day(day, weekLong, zones: zones, calendar: calendar).pulseMinutes, minutes)
        }, "every day of a history: \(whole)")
        check(PulseMinutesLog.days([], zones: zones, calendar: calendar).isEmpty, "no readings, no days")

        let today = PulseMinutesLog.day(at(9, 15), late + run, zones: zones, calendar: calendar)
        check(today.samples.count == 6 && today.samples.first?.date == at(9, 0, 4), "the day's own readings, in order")
        check(near(today.pulseMinutes, 2), "\(today.pulseMinutes)")
        check(today.peak == 150 && today.lowest == 60, "highest and lowest")
        let morning = PulseMinutesLog.session(from: at(9, 10), to: at(9, 10, 5), late + run.reversed(), zones: zones)
        check(morning.samples == run && near(morning.pulseMinutes, 2), "a workout's own minutes, in order")
        check(near(morning.mean, 340 / 3) && morning.peak == 150, "its mean and highest")
        // Six minutes at 150 across midnight: two minutes of a workout that ends at 00:00, four of one that ends 00:02.
        let toMidnight = PulseMinutesLog.session(from: at(8, 23, 50), to: at(9, 0), late, zones: zones)
        let past = PulseMinutesLog.session(from: at(8, 23, 50), to: at(9, 0, 2), late, zones: zones)
        check(near(toMidnight.pulseMinutes, 2) && near(past.pulseMinutes, 4), "a workout stops at its end, not at midnight")
        check(PulseMinutesLog.session(from: at(9, 14), to: at(9, 15), run, zones: zones).mean == nil, "no readings, no mean")

        check(PulseMinutesLog.parts([pulse(at(9, 8), 80), pulse(at(9, 8, 10), 80), pulse(at(9, 8, 21), 80)]) == [0, 0, 1],
              "a break of more than ten minutes starts a new line")
        check([10, 22, 36, 62, 132, 400].map { PulseMinutesLog.tickMinutes($0 * 60) } == [2, 5, 10, 10, 20, 60],
              "marks on a workout's axis")
        let yesterday = PulseMinutesLog.day(at(8, 12), late, zones: zones, calendar: calendar)
        check(near(yesterday.pulseMinutes, 6), "the next day's first reading closes the last minutes: \(yesterday.pulseMinutes)")

        let dense = (0..<1_000).map { pulse(at(9, 6).addingTimeInterval(Double($0) * 5), $0 == 517 ? 190 : 90) }
        let thin = PulseMinutesLog.thinned(dense, to: 100)
        check(thin.count == 100 && thin.contains { $0.bpm == 190 }, "a hundred points, the peak kept")
        check(PulseMinutesLog.thinned(run, to: 100).count == 3, "few readings stay as they are")

        // A day cut out of a long history by halving is the same as going through all of it.
        let history = (0..<5_000).map { pulse(at(9, 18).addingTimeInterval(-Double($0 / 2) * 600), 60 + Double($0 % 40)) }
        for (from, to) in [(at(9, 0), at(10, 0)), (at(8, 0), at(9, 0)), (at(9, 18), at(9, 19)), (at(9, 12), at(9, 12, 10)),
                           (at(10, 0), at(11, 0)), (at(9, 0).addingTimeInterval(-86_400 * 400), at(10, 0)), (at(9, 5), at(9, 4))] {
            let all = history.filter { $0.date >= from && $0.date < to }
            check(Array(PulseHistory.slice(history, from: from, to: to, date: \.date)) == all, "\(from)–\(to): \(all.count) readings")
        }
        check(PulseHistory.slice([PulseSample](), from: at(9, 0), to: at(10, 0), date: \.date).isEmpty, "no history, no readings")

        // Each complete kilometre uses only pulse measured alongside distance.
        let distance = [
            PulseDistanceInterval(start: at(9, 10), end: at(9, 10, 1), meters: 500),
            PulseDistanceInterval(start: at(9, 10, 1), end: at(9, 10, 2), meters: 500),
            PulseDistanceInterval(start: at(9, 10, 2), end: at(9, 10, 3), meters: 1000),
            PulseDistanceInterval(start: at(9, 10, 3), end: at(9, 10, 4), meters: 300)
        ]
        let p = [pulse(at(9, 10), 100), pulse(at(9, 10, 1), 140), pulse(at(9, 10, 2), 160), pulse(at(9, 10, 3), 180)]
        let splits = PulseDistanceLog.kilometers(distance, pulse: p)
        check(splits.count == 2 && near(splits[0].mean, 120) && near(splits[1].mean, 160), "complete km, distance weighted")
        check(near(PulseDistanceLog.average(splits), 140), "mean over two complete km")
        let missing = PulseDistanceLog.kilometers(distance, pulse: [])
        check(missing.count == 2 && missing.allSatisfy { $0.mean == nil }, "no pulse means no fabricated average")
        check(PulseDistanceLog.average(missing) == nil, "no data, no average")
        check(PulseDistanceLog.kilometers(Array(distance.prefix(1)), pulse: p).isEmpty, "no complete kilometre")

        print("Pulse minute tests passed.")
    }
}
