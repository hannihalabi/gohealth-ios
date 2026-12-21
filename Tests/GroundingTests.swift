import Foundation

@main
struct GroundingTests {
    static var failures = 0
    static func check(_ condition: Bool, _ message: String, line: Int = #line) {
        if !condition { failures += 1; print("line \(line): \(message)") }
    }
    static func near(_ a: Double, _ b: Double, _ slack: Double = 1e-6) -> Bool { abs(a - b) <= slack }

    static func main() {
        choices()
        effect()
        packets()
        room()
        guard failures == 0 else { print("\(failures) grounding checks failed."); exit(1) }
        print("Grounding tests passed.")
    }

    static func choices() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int = 9) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        let year = (0..<365).map { calendar.date(byAdding: .day, value: $0, to: at(1))! }
        let sounds = year.map { GroundingSound.choice(on: $0, calendar: calendar) }
        check(sounds == year.map { GroundingSound.choice(on: $0.addingTimeInterval(12 * 3600), calendar: calendar) },
              "the same choice all day")
        // The date alone decides, in any time zone and just after midnight.
        for zone in ["UTC", "America/Los_Angeles", "Asia/Tokyo", "Europe/Stockholm"] {
            var other = Calendar(identifier: .gregorian)
            other.timeZone = TimeZone(identifier: zone)!
            for (index, sound) in sounds.enumerated().prefix(120) {
                for (hour, minute) in [(0, 1), (12, 0), (23, 59)] {
                    let date = other.date(from: DateComponents(year: 2026, month: 12, day: 1 + index, hour: hour, minute: minute))!
                    check(GroundingSound.choice(on: date, calendar: other) == sound, "\(date) in \(zone)")
                }
            }
        }
        check(GroundingSound.choice(on: at(21), calendar: calendar) == .noise, "white noise on its first day")
        check((170...195).contains(sounds.filter { $0 == .noise }.count), "about as many of each")
        check(!zip(zip(sounds, sounds.dropFirst()), sounds.dropFirst(2)).contains { $0.0 == $0.1 && $0.1 == $1 },
              "never three days in a row")
        check(zip(sounds, sounds.dropFirst(2)).contains { $0 != $1 }, "not simply every other day")

        let noise = GroundingChapter.whiteNoise
        check(noise.sound == .noise && noise.file == "white-noise" && noise.duration == 600, "the white noise")
        check(GroundingChapter.all.allSatisfy { $0.sound == .stoic }, "the chapters are the Stoics'")

        // The day's choice alone fills the goal.
        var days = ListeningDays()
        let stoicDay = (1...31).map { at($0) }.first { GroundingSound.choice(on: $0, calendar: calendar) == .stoic }!
        let noiseDay = (1...31).map { at($0) }.first { GroundingSound.choice(on: $0, calendar: calendar) == .noise }!
        check(days.choice(on: noiseDay, calendar: calendar) == .noise, "the app's choice before any listening")
        days.settle(.noise, on: noiseDay, calendar: calendar)
        days.hear("kapitel-01", 0...232, at: noiseDay, calendar: calendar)
        check(days.value(on: noiseDay, calendar: calendar) == 0, "a chapter does not count on a day of white noise")
        days.hear(noise.id, 0...300, at: noiseDay, calendar: calendar)
        check(near(days.value(on: noiseDay, calendar: calendar), 0.5), "half the white noise")
        days.hear(noise.id, 300...597.5, at: noiseDay, calendar: calendar)
        check(days.value(on: noiseDay, calendar: calendar) == 1, "all of it is the goal")
        days.settle(.stoic, on: noiseDay, calendar: calendar)
        check(days.choice(on: noiseDay, calendar: calendar) == .noise, "a settled choice stays")
        days.settle(.stoic, on: stoicDay, calendar: calendar)
        days.hear(noise.id, 0...600, at: stoicDay, calendar: calendar)
        days.add(600, at: stoicDay, calendar: calendar)
        check(days.value(on: stoicDay, calendar: calendar) == 0, "white noise does not count on a day of the Stoics")
        days.hear("kapitel-01", 0...232, at: stoicDay, calendar: calendar)
        check(days.value(on: stoicDay, calendar: calendar) == 1, "a chapter does")
        check(GroundingChapter.next(ListeningDays(), now: noiseDay, calendar: calendar).number == 1, "chapters from the first")

        // A day begun before there was a choice keeps its chapter.
        let old = try! JSONDecoder().decode(ListeningDays.self, from: Data(
            #"{"seconds":{"\#(ListeningDays.key(noiseDay, calendar: calendar))":116.3},"reach":{"\#(ListeningDays.key(noiseDay, calendar: calendar))":{"kapitel-01":116.3}}}"#.utf8))
        check(old.choice(on: noiseDay, calendar: calendar) == .stoic, "begun as a chapter")
        check(near(old.value(on: noiseDay, calendar: calendar), 0.5), "and counted as one")
        check(try! JSONDecoder().decode(ListeningDays.self, from: JSONEncoder().encode(days)) == days, "choices as JSON")
    }

    static func effect() {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000), end = start.addingTimeInterval(600)
        func pulse(_ every: Double, from: Double = -30, to: Double = 600, _ bpm: (Double) -> Double) -> [PulseSample] {
            stride(from: from, through: to, by: every).map { PulseSample(date: start.addingTimeInterval($0), bpm: bpm($0)) }
        }
        let calmer = PulseEffect(from: start, to: end, pulse(1) { 70 - max($0, 0) / 75 })!
        check(calmer.verdict == .lowered && (-8 ... -6).contains(calmer.change), "\(calmer)")
        check(PulseEffect(from: start, to: end, pulse(1) { _ in 64 })!.verdict == .unchanged, "the same pulse")
        check(PulseEffect(from: start, to: end, pulse(1) { 64 + max($0, 0) / 100 })!.verdict == .raised, "a higher pulse")
        check(PulseEffect(before: 66, after: 64).verdict == .unchanged, "two beats are within what a watch can be off by")
        check(PulseEffect(before: 66, after: 63).verdict == .lowered, "three are not")
        // Walking to the sofa just before does not make the drop bigger when there are close readings.
        let walked = pulse(1, from: -30) { $0 < 0 ? 64 : 64 } + pulse(5, from: -500, to: -70) { _ in 100 }
        check(PulseEffect(from: start, to: end, walked)!.verdict == .unchanged, "the walk before is left out")
        // One odd reading does not decide.
        var odd = pulse(20) { _ in 64 }
        odd.append(PulseSample(date: end.addingTimeInterval(-5), bpm: 150))
        check(PulseEffect(from: start, to: end, odd)!.verdict == .unchanged, "an odd reading")
        // A watch that writes to Apple Hälsa every other minute.
        let sparse = pulse(120, from: -600) { $0 <= 120 ? 72 : 64 }
        check(PulseEffect(from: start, to: end, sparse)!.verdict == .lowered, "few readings")
        check(PulseEffect(from: start, to: end, pulse(1, from: 200) { _ in 60 }) == nil, "nothing before")
        check(PulseEffect(from: start, to: end, []) == nil, "no pulse")
        check(PulseEffect(from: start, to: start.addingTimeInterval(120), pulse(1) { _ in 60 }) == nil, "too short")

        var run = GroundingRun(start: start)
        for sample in pulse(1, from: -200, { 70 - max($0, 0) / 75 }) { run.add(sample) }
        run.hear(until: end)
        run.hear(until: start)
        check(run.length == 600 && run.isLongEnough, "the end only moves on")
        check(run.beats.first!.at >= -120 && run.beats.count < 260, "\(run.beats.count) readings kept")
        check(run.effect()?.verdict == .lowered, "the run's own readings")
        check(run.effect(pulse(5) { _ in 90 }) == run.effect(), "Apple Hälsa's are not mixed in when there are enough")
        var quiet = GroundingRun(start: start, end: end)
        check(quiet.effect() == nil && quiet.effect(sparse)?.verdict == .lowered, "from Apple Hälsa alone")
        quiet.add(PulseSample(date: start, bpm: 61.4))
        check(try! JSONDecoder().decode(GroundingRun.self, from: JSONEncoder().encode(run)).beats == run.beats, "as JSON")
    }

    static func packets() {
        check(PulsePacket.bpm([0x00, 62]) == 62, "one byte")
        check(PulsePacket.bpm([0x01, 62, 0]) == 62, "two bytes")
        check(PulsePacket.bpm([0x16, 71, 0xE8, 0x03]) == 71, "contact and the time between beats")
        check(PulsePacket.bpm([0x04, 71]) == nil, "no contact with the skin")
        check(PulsePacket.bpm([0x00, 0]) == nil && PulsePacket.bpm([]) == nil && PulsePacket.bpm([0x01, 62]) == nil,
              "nothing to read")
    }

    static func room() {
        /// The weighting's effect on a tone.
        func weighted(_ frequency: Double, _ rate: Double) -> Double {
            var filter = AWeighting(sampleRate: rate)
            let tone = (0..<Int(rate)).map { Float(0.5 * sin(2 * .pi * frequency * Double($0) / rate)) }
            _ = tone.withUnsafeBufferPointer { filter.level($0) }
            return tone.withUnsafeBufferPointer { filter.level($0) } - 10 * log10(0.125)
        }
        for rate in [44_100.0, 48_000] {
            check(near(weighted(1000, rate), 0, 0.1), "1 kHz \(weighted(1000, rate))")
            check(near(weighted(100, rate), -19.1, 0.3), "100 Hz \(weighted(100, rate))")
            check(near(weighted(4000, rate), 1.0, 0.4), "4 kHz \(weighted(4000, rate))")
        }

        var meter = QuietMeter()
        check(!meter.isQuiet && !meter.isUnderLimit, "nothing measured yet")
        for _ in 0..<29 { meter.add(-75, seconds: 0.1) }
        check(meter.isUnderLimit && !meter.isQuiet && meter.progress > 0.9, "not yet three seconds")
        meter.add(-75, seconds: 0.11)
        check(meter.isQuiet, "three quiet seconds")
        meter.add(-45, seconds: 0.1)
        check(!meter.isQuiet && !meter.isUnderLimit && meter.loudness > QuietMeter.calm, "a voice")
        meter.add(-80, seconds: 0.2)
        check(!meter.isUnderLimit, "a pause between words is not silence")
        for _ in 0..<40 { meter.add(-80, seconds: 0.1) }
        check(meter.isQuiet && meter.loudness < QuietMeter.calm, "quiet again")
        meter.add(-.infinity, seconds: 0.1)
        check(meter.isQuiet && meter.loudness >= 0, "a dead microphone's level")
    }
}
