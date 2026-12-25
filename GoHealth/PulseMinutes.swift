import Foundation

/**
 Pulse minutes, shown as HPₘ, "High Pulse/minute": minutes with a pulse over 130, from the heart rate the watch writes to Apple Hälsa; at least ten a day to
 begin with. A reading holds until the next one, but for at most ten minutes, so a watch left on the table does not
 count. The zones, from 220 minus the age, colour the pulse in the charts. Foundation only, so the tests can run it with
 swiftc.
 */
struct PulseZones: Equatable {
    /// The daily goal, in pulse minutes.
    static let goal = 10.0
    /// A minute counts when the pulse is over this.
    static let threshold = 130.0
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

    /// What a minute at `bpm` is worth: one over 130, otherwise nothing.
    func weight(_ bpm: Double) -> Double {
        bpm > Self.threshold ? 1 : 0
    }

    /// The pulse where a zone begins.
    func floor(of zone: Int) -> Double { maximum * (0.4 + 0.1 * Double(zone)) }
}

struct PulseSample: Equatable {
    let date: Date
    let bpm: Double
}

/// Finds a day in a long history without going through all of it: years from a watch are hundreds of thousands of
/// readings, and Aktivitet only needs today's.
enum PulseHistory {
    /// The readings from `start` up to, but not at, `end`. `readings` must be newest first, as Apple Hälsa gives them.
    static func slice<Reading>(_ readings: [Reading], from start: Date, to end: Date,
                               date: (Reading) -> Date) -> ArraySlice<Reading> {
        /// The first reading older than `limit`, by halving.
        func firstBefore(_ limit: Date) -> Int {
            var low = 0, high = readings.count
            while low < high {
                let middle = (low + high) / 2
                if date(readings[middle]) < limit { high = middle } else { low = middle + 1 }
            }
            return low
        }
        guard start < end else { return readings[0..<0] }
        let first = firstBefore(end)
        return readings[first..<max(first, firstBefore(start))]
    }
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
        days(newestFirst: samples.sorted { $0.date > $1.date }, zones: zones, calendar: calendar) { $0 }
    }

    /// The same from a whole history, newest first as Apple Hälsa gives it: one pass that asks the calendar only once a
    /// day, as years from a watch are hundreds of thousands of readings.
    static func days<Reading>(newestFirst readings: [Reading], zones: PulseZones, calendar: Calendar,
                              sample: (Reading) -> PulseSample) -> [Date: Double] {
        var result: [Date: Double] = [:]
        var start = Date.distantFuture, total = 0.0
        /// The reading after this one, which ends it.
        var next: Date?
        for reading in readings {
            let sample = sample(reading)
            if sample.date < start {
                if next != nil { result[start] = total }
                start = calendar.startOfDay(for: sample.date)
                total = 0
            }
            let held = min(max((next ?? sample.date.addingTimeInterval(60)).timeIntervalSince(sample.date), 0), PulseZones.reach) / 60
            total += held * zones.weight(sample.bpm)
            next = sample.date
        }
        if next != nil { result[start] = total }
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

/// Walking/running distance from one time bucket. HealthKit supplies cumulative distance in metres.
struct PulseDistanceInterval: Equatable {
    let start: Date
    let end: Date
    let meters: Double
}

/// Puls/km: distance-weighted average heart rate for each complete kilometre.
/// Distance within a minute is assumed uniform; pulse gaps contribute no measured distance.
struct KilometerPulse: Identifiable, Equatable {
    let id: Int
    let coveredMeters: Double
    let weightedPulse: Double

    var mean: Double? { coveredMeters > 0 ? weightedPulse / coveredMeters : nil }
    var coverage: Double { min(1, coveredMeters / 1000) }
}

enum PulseDistanceLog {
    static func kilometers(_ distances: [PulseDistanceInterval], pulse: [PulseSample]) -> [KilometerPulse] {
        let sorted = pulse.filter { $0.bpm.isFinite && $0.bpm > 0 }.sorted { $0.date < $1.date }
        var result: [KilometerPulse] = []
        var index = 0
        var remaining = 1000.0, covered = 0.0, weighted = 0.0

        for interval in distances.sorted(by: { $0.start < $1.start }) {
            let seconds = interval.end.timeIntervalSince(interval.start)
            guard seconds > 0, interval.meters.isFinite, interval.meters > 0 else { continue }
            while index + 1 < sorted.count, sorted[index + 1].date <= interval.start { index += 1 }
            var measuredSeconds = 0.0, pulseSeconds = 0.0
            var cursor = index
            while cursor < sorted.count, sorted[cursor].date < interval.end {
                let sample = sorted[cursor]
                let next = cursor + 1 < sorted.count ? sorted[cursor + 1].date : sample.date.addingTimeInterval(60)
                let stop = min(next, sample.date.addingTimeInterval(PulseZones.reach), interval.end)
                let overlap = max(0, stop.timeIntervalSince(max(sample.date, interval.start)))
                measuredSeconds += overlap
                pulseSeconds += overlap * sample.bpm
                if next >= interval.end { break }
                cursor += 1
            }
            let coverage = min(1, measuredSeconds / seconds)
            let mean = measuredSeconds > 0 ? pulseSeconds / measuredSeconds : 0
            var distance = interval.meters
            while distance > 0.000001 {
                let part = min(distance, remaining)
                let measured = part * coverage
                covered += measured
                weighted += measured * mean
                remaining -= part
                distance -= part
                if remaining <= 0.000001 {
                    result.append(KilometerPulse(id: result.count + 1, coveredMeters: covered, weightedPulse: weighted))
                    remaining = 1000
                    covered = 0
                    weighted = 0
                }
            }
        }
        return result
    }

    static func average(_ kilometers: [KilometerPulse]) -> Double? {
        let covered = kilometers.reduce(0) { $0 + $1.coveredMeters }
        guard covered > 0 else { return nil }
        return kilometers.reduce(0) { $0 + $1.weightedPulse } / covered
    }
}
