import Foundation

/**
 Pulsminuter: minutes with a raised pulse, from the heart rate the watch writes to Apple Hälsa. A minute at 60 % of the
 maximum pulse or more counts once and at 80 % or more twice, as Garmin counts intensity minutes. The maximum is 220
 minus the age. A reading holds until the next one, but for at most ten minutes, so a watch left on the table does not
 count. Foundation only, so the tests can run it with swiftc.
 */
struct PulseZones: Equatable {
    /// The daily goal, in pulse minutes.
    static let goal = 30.0
    /// The age when the profile has none.
    static let defaultAge = 40
    /// The longest a reading speaks for.
    static let reach: TimeInterval = 10 * 60

    let maximum: Double

    init(age: Int?) {
        maximum = 220 - Double(min(max(age ?? Self.defaultAge, 15), 100))
    }

    /// 1 to 5 from 50, 60, 70, 80 and 90 % of the maximum; 0 under 50 %.
    func zone(_ bpm: Double) -> Int {
        let share = bpm / maximum
        return share >= 0.9 ? 5 : share >= 0.8 ? 4 : share >= 0.7 ? 3 : share >= 0.6 ? 2 : share >= 0.5 ? 1 : 0
    }

    /// What a minute at `bpm` is worth: nothing under zone 2, one in zones 2–3 and two in zones 4–5.
    func weight(_ bpm: Double) -> Double {
        switch zone(bpm) {
        case 4, 5: 2
        case 2, 3: 1
        default: 0
        }
    }

    /// The pulse where a zone begins.
    func floor(of zone: Int) -> Double { maximum * (0.4 + 0.1 * Double(zone)) }
}

struct PulseSample: Equatable {
    let date: Date
    let bpm: Double
}

/// The pulse through a day, or through one workout, in detail.
struct PulseDay {
    /// The readings, oldest first.
    let samples: [PulseSample]
    /// Minutes in zones 1 to 5, by zone.
    let zoneMinutes: [Int: Double]
    let pulseMinutes: Double
    var peak: Double? { samples.map(\.bpm).max() }
    var lowest: Double? { samples.map(\.bpm).min() }
    var mean: Double? { samples.isEmpty ? nil : samples.reduce(0) { $0 + $1.bpm } / Double(samples.count) }
}

enum PulseMinutesLog {
    /// Minutes in each zone and the pulse minutes for readings in order, each holding until the next (or `until`) for
    /// at most `PulseZones.reach`.
    static func score(_ samples: [PulseSample], until end: Date? = nil, zones: PulseZones)
        -> (zoneMinutes: [Int: Double], pulseMinutes: Double) {
        var minutes: [Int: Double] = [:]
        var total = 0.0
        for (index, sample) in samples.enumerated() {
            let next = index + 1 < samples.count ? samples[index + 1].date : (end ?? sample.date.addingTimeInterval(60))
            let held = min(max(next.timeIntervalSince(sample.date), 0), PulseZones.reach) / 60
            let zone = zones.zone(sample.bpm)
            if zone > 0 { minutes[zone, default: 0] += held }
            total += held * zones.weight(sample.bpm)
        }
        return (minutes, total)
    }

    /// The pulse minutes of every day with readings, keyed by the start of the day. A reading counts on its own day.
    static func days(_ samples: [PulseSample], zones: PulseZones, calendar: Calendar) -> [Date: Double] {
        let ordered = samples.sorted { $0.date < $1.date }
        var result: [Date: Double] = [:]
        for (index, sample) in ordered.enumerated() {
            let day = calendar.startOfDay(for: sample.date)
            let next = index + 1 < ordered.count ? ordered[index + 1].date : sample.date.addingTimeInterval(60)
            let held = min(max(next.timeIntervalSince(sample.date), 0), PulseZones.reach) / 60
            result[day, default: 0] += held * zones.weight(sample.bpm)
        }
        return result
    }

    /// One day in detail, from readings in any order. Readings up to ten minutes into the next day close the last
    /// minutes of this one.
    static func day(_ day: Date, _ samples: [PulseSample], zones: PulseZones, calendar: Calendar) -> PulseDay {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let inside = samples.filter { $0.date >= start && $0.date < end }.sorted { $0.date < $1.date }
        let after = samples.filter { $0.date >= end }.map(\.date).min()
        let scored = score(inside, until: after ?? inside.last.map { $0.date.addingTimeInterval(60) }, zones: zones)
        return PulseDay(samples: inside, zoneMinutes: scored.zoneMinutes, pulseMinutes: scored.pulseMinutes)
    }

    /// A workout in detail, from readings in any order: only those from its start to its end, also past midnight.
    static func session(from start: Date, to end: Date, _ samples: [PulseSample], zones: PulseZones) -> PulseDay {
        let inside = samples.filter { $0.date >= start && $0.date < end }.sorted { $0.date < $1.date }
        let scored = score(inside, until: end, zones: zones)
        return PulseDay(samples: inside, zoneMinutes: scored.zoneMinutes, pulseMinutes: scored.pulseMinutes)
    }

    /// Which unbroken stretch each reading belongs to: a new one where the watch was off for longer than a reading
    /// holds, so a chart does not draw a line across the gap.
    static func parts(_ samples: [PulseSample]) -> [Int] {
        var part = 0
        return samples.indices.map { index in
            if index > 0, samples[index].date.timeIntervalSince(samples[index - 1].date) > PulseZones.reach { part += 1 }
            return part
        }
    }

    /// Minutes between the marks on a workout's time axis, for four to seven of them.
    static func tickMinutes(_ length: TimeInterval) -> Int {
        let minutes = length / 60
        return [2, 5, 10, 15, 20, 30, 60, 120].first { minutes / Double($0) <= 7 } ?? 240
    }

    /// At most `count` points for a chart: the mean of each run of readings, so a day of readings every few seconds
    /// still draws quickly. The highest reading of the day is kept as it is.
    static func thinned(_ samples: [PulseSample], to count: Int) -> [PulseSample] {
        guard samples.count > count, count > 1 else { return samples }
        let size = Int((Double(samples.count) / Double(count)).rounded(.up))
        let peak = samples.max { $0.bpm < $1.bpm }
        return stride(from: 0, to: samples.count, by: size).map { start in
            let run = samples[start..<min(start + size, samples.count)]
            if let peak, run.contains(peak) { return peak }
            let mean = run.reduce(0) { $0 + $1.bpm } / Double(run.count)
            return PulseSample(date: run[run.startIndex + run.count / 2].date, bpm: mean)
        }
    }
}
