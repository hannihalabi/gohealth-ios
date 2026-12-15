import Foundation

/**
 Dagens mål under Återhämtning, for the autonomic nervous system: Sömn as before, Grounding as real listening time, Vilopuls
 as hours with a calm pulse and HRV against the person's own normal. Foundation only, so the tests can run it with swiftc
 (together with PulseMinutes.swift for the pulse readings).
 */

// MARK: - Vilopuls

/// Hours of the day with a calm pulse. 40–70 beats a minute: up to 70, where higher resting pulse begins to add risk
/// (Zhang et al., CMAJ 2016), and down to 40, which is normal asleep and for well-trained people. The goal is eight
/// hours: the seven hours of sleep adults need (AASM/SRS 2015), when the pulse falls, and a calm hour awake.
enum CalmPulse {
    static let range: ClosedRange<Double> = 40...70
    /// The daily goal, in hours.
    static let goal = 8.0

    static func isCalm(_ bpm: Double) -> Bool { range.contains(bpm) }

    /// Hours with a calm pulse on every day with readings, keyed by the start of the day. A reading holds until the next
    /// for at most `PulseZones.reach`, so a watch left on the table counts nothing, and counts on its own day.
    static func days(_ samples: [PulseSample], calendar: Calendar) -> [Date: Double] {
        let ordered = samples.sorted { $0.date < $1.date }
        var result: [Date: Double] = [:]
        for (index, sample) in ordered.enumerated() {
            let day = calendar.startOfDay(for: sample.date)
            let next = index + 1 < ordered.count ? ordered[index + 1].date : sample.date.addingTimeInterval(60)
            let held = min(max(next.timeIntervalSince(sample.date), 0), PulseZones.reach)
            result[day, default: 0] += isCalm(sample.bpm) ? held / 3600 : 0
        }
        return result
    }

    /// One day's calm hours from readings in any order; nil when the day has none. Readings just after midnight close
    /// the last minutes of the day.
    static func hours(on day: Date, _ samples: [PulseSample], calendar: Calendar) -> Double? {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let inside = samples.filter { $0.date >= start && $0.date < end }.sorted { $0.date < $1.date }
        guard !inside.isEmpty else { return nil }
        let after = samples.filter { $0.date >= end }.map(\.date).min()
        var hours = 0.0
        for (index, sample) in inside.enumerated() where isCalm(sample.bpm) {
            let next = index + 1 < inside.count ? inside[index + 1].date : (after ?? sample.date.addingTimeInterval(60))
            hours += min(max(next.timeIntervalSince(sample.date), 0), PulseZones.reach) / 3600
        }
        return hours
    }
}

// MARK: - HRV

/// HRV against the person's own normal. HRV differs a lot between people, so the goal is personal: at least the floor of
/// the normal, the mean of up to 30 days before less half a standard deviation (the smallest worthwhile change in
/// HRV-guided training). A day under it means the body has not quite recovered.
enum HRVGoal {
    /// The mean HRV of every day with readings, keyed by the start of the day.
    static func days(_ samples: [(date: Date, value: Double)], calendar: Calendar) -> [Date: Double] {
        var sums: [Date: (total: Double, count: Int)] = [:]
        for sample in samples where sample.value > 0 && sample.value.isFinite {
            let day = calendar.startOfDay(for: sample.date)
            sums[day, default: (0, 0)].total += sample.value
            sums[day, default: (0, 0)].count += 1
        }
        return sums.mapValues { $0.total / Double($0.count) }
    }

    /// The day's goal: the mean less half a standard deviation of up to 30 days before it, from at least four of
    /// them; with fewer, of every day there is. nil with fewer than four days in all.
    static func target(before day: Date, _ days: [Date: Double], calendar: Calendar) -> Double? {
        let start = calendar.startOfDay(for: day)
        let earliest = calendar.date(byAdding: .day, value: -30, to: start) ?? start
        let prior = days.filter { $0.key >= earliest && $0.key < start }.map(\.value)
        let values = prior.count >= 4 ? prior : Array(days.filter { $0.key != start }.values)
        guard values.count >= 4 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
        return max(mean - variance.squareRoot() / 2, 1)
    }
}

// MARK: - Grounding

/// Real listening time, from looks at the player a couple of times a second. Only the time the clip actually plays and
/// can be heard counts: never more than the clock moved, never more than the clip moved, so skipping ahead, a paused
/// clip, a muted phone or an app in the background adds nothing.
struct ListeningMeter {
    /// The daily goal, in seconds.
    static let goal: TimeInterval = 10 * 60
    /// The most one look may count; a longer gap means the app was stopped in between.
    static let longestStep: TimeInterval = 2
    /// Room for the clock and the clip being read a moment apart.
    static let slack = 1.05

    private var last: (clock: TimeInterval, media: Double)?

    /// One look at the player: the monotonic clock, where the clip is and whether it is playing and heard. Returns the
    /// seconds of real listening since the last look.
    mutating func tick(clock: TimeInterval, media: Double, listening: Bool) -> TimeInterval {
        defer { last = listening && media.isFinite ? (clock, media) : nil }
        guard listening, media.isFinite, let last else { return 0 }
        let wall = clock - last.clock
        let played = media - last.media
        guard wall > 0, played > 0 else { return 0 }
        return min(wall, played * Self.slack, Self.longestStep)
    }

    /// Forgets the last look, after a pause or a new clip.
    mutating func reset() { last = nil }
}

/// Seconds listened per day, by the day's date as "2026-12-15" in the phone's calendar.
struct ListeningDays: Codable, Equatable {
    private(set) var seconds: [String: Double] = [:]

    init(seconds: [String: Double] = [:]) {
        self.seconds = seconds
    }

    static func key(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    mutating func add(_ amount: TimeInterval, at date: Date, calendar: Calendar) {
        guard amount > 0, amount.isFinite else { return }
        seconds[Self.key(date, calendar: calendar), default: 0] += amount
    }

    func seconds(on date: Date, calendar: Calendar) -> TimeInterval {
        seconds[Self.key(date, calendar: calendar)] ?? 0
    }

    /// Minutes per day, for the Grounding page.
    func minutes(calendar: Calendar) -> [(date: Date, value: Double)] {
        seconds.compactMap { key, value in
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            else { return nil }
            return (date, value / 60)
        }
        .sorted { $0.date < $1.date }
    }
}
