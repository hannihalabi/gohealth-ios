import Foundation

/**
 Dagens mål under Återhämtning, for the autonomic nervous system: Sömn as before, Grounding as a chapter heard to the
 end, Vilopuls as hours with a calm pulse and HRV against the person's own normal. Foundation only, so the tests can run
 it with swiftc (together with PulseMinutes.swift for the pulse readings).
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

/// One chapter of Grounding's material, "Stoicism morning discipline": an intro, seven principles and a closing, in
/// English. The sound is the file grounding-01.m4a and on in the app's GroundingAudio folder; the length is the file's.
struct GroundingChapter: Identifiable, Equatable {
    /// 1 to 9, in the order of the series.
    let number: Int
    let title: String
    /// The title in the recording.
    let original: String
    let duration: TimeInterval

    var id: String { String(format: "kapitel-%02d", number) }
    var file: String { String(format: "grounding-%02d", number) }

    /// Seconds before the end that still count as heard to the end: the last look at the player comes up to half a
    /// second before it, and every chapter ends in a pause.
    static let endSlack: TimeInterval = 3

    func isFinished(_ reach: Double) -> Bool { reach >= duration - Self.endSlack }

    /// How much of the chapter `reach` is, 0 to 1.
    func share(_ reach: Double) -> Double { min(max(reach / duration, 0), 1) }

    static let all: [GroundingChapter] = [
        GroundingChapter(number: 1, title: "Därför spelar morgonen roll", original: "Intro: Why your mornings matter",
                         duration: 232.6),
        GroundingChapter(number: 2, title: "Tacksamhet före ambition", original: "Gratitude before ambition",
                         duration: 325.5),
        GroundingChapter(number: 3, title: "Ge dagen goda ord", original: "Speak life into your day", duration: 405.4),
        GroundingChapter(number: 4, title: "Rör kroppen, byt läge", original: "Move your body, shift your state",
                         duration: 409.9),
        GroundingChapter(number: 5, title: "Mata sinnet först", original: "Feed your mind first", duration: 442.1),
        GroundingChapter(number: 6, title: "Se den du håller på att bli", original: "Visualize the person you're becoming",
                         duration: 439.1),
        GroundingChapter(number: 7, title: "Tysta bruset, hör din sanning", original: "Silence the noise, hear your truth",
                         duration: 596.4),
        GroundingChapter(number: 8, title: "Sätt en avsikt, inte bara mål", original: "Set intention, not just goals",
                         duration: 452.5),
        GroundingChapter(number: 9, title: "Solen går upp igen", original: "Closing: The sun rises again", duration: 274.6)
    ]

    /// The chapter to listen to: one begun today and not finished, the furthest heard first; else the one after the
    /// last finished, the latest day's highest, and the first again after the last; the first when none is finished.
    static func next(_ log: ListeningDays, now: Date, calendar: Calendar, chapters: [GroundingChapter] = all) -> GroundingChapter {
        let today = log.reach[ListeningDays.key(now, calendar: calendar)] ?? [:]
        let begun = chapters.filter { chapter in today[chapter.id].map { $0 > 0 && !chapter.isFinished($0) } ?? false }
        if let furthest = begun.max(by: { $0.share(today[$0.id] ?? 0) < $1.share(today[$1.id] ?? 0) }) {
            return furthest
        }
        for key in log.reach.keys.sorted(by: >) {
            let heard = log.reach[key] ?? [:]
            if let last = chapters.filter({ chapter in heard[chapter.id].map(chapter.isFinished) ?? false }).last,
               let index = chapters.firstIndex(of: last) {
                return chapters[(index + 1) % chapters.count]
            }
        }
        return chapters[0]
    }
}

/// Real listening time, from looks at the player a couple of times a second. Only the time the clip actually plays and
/// can be heard counts: never more than the clock moved, never more than the clip moved, so skipping ahead, a paused
/// clip, a muted phone or an app in the background adds nothing.
struct ListeningMeter {
    /// The most one look may count; a longer gap means the app was stopped in between.
    static let longestStep: TimeInterval = 2
    /// Room for the clock and the clip being read a moment apart.
    static let slack = 1.05

    private var last: (clock: TimeInterval, media: Double)?
    /// The stretch of the clip the last look heard, when the clip moved in step with the clock; nil after a skip, a
    /// long gap or a look that counted nothing.
    private(set) var heard: ClosedRange<Double>?

    /// One look at the player: the monotonic clock, where the clip is and whether it is playing and heard. Returns the
    /// seconds of real listening since the last look.
    mutating func tick(clock: TimeInterval, media: Double, listening: Bool) -> TimeInterval {
        let previous = last
        last = listening && media.isFinite ? (clock, media) : nil
        heard = nil
        guard listening, media.isFinite, let previous else { return 0 }
        let wall = clock - previous.clock
        let played = media - previous.media
        guard wall > 0, played > 0 else { return 0 }
        if wall <= Self.longestStep && played <= wall * Self.slack + 0.1 {
            heard = previous.media...media
        }
        return min(wall, played * Self.slack, Self.longestStep)
    }

    /// Forgets the last look, after a pause or a new clip.
    mutating func reset() {
        last = nil
        heard = nil
    }
}

/// Listening per day, by the day's date as "2026-12-15" in the phone's calendar: the seconds, and how far into each
/// chapter the listening reached without a gap. The goal is one chapter heard from start to end in a day.
struct ListeningDays: Codable, Equatable {
    private(set) var seconds: [String: Double] = [:]
    /// Seconds into each chapter, by day and then by chapter id.
    private(set) var reach: [String: [String: Double]] = [:]

    /// The furthest a look may start past what was heard and still carry on from it: a look at the player that came
    /// late.
    static let join: TimeInterval = 5
    /// The goal before the chapters, ten minutes; days from then count by it.
    private static let minutesGoal: TimeInterval = 10 * 60

    init(seconds: [String: Double] = [:], reach: [String: [String: Double]] = [:]) {
        self.seconds = seconds
        self.reach = reach
    }

    /// Also what was saved before the chapters, with the seconds alone.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        seconds = try container.decodeIfPresent([String: Double].self, forKey: .seconds) ?? [:]
        reach = try container.decodeIfPresent([String: [String: Double]].self, forKey: .reach) ?? [:]
    }

    static func key(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func date(_ key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    mutating func add(_ amount: TimeInterval, at date: Date, calendar: Calendar) {
        guard amount > 0, amount.isFinite else { return }
        seconds[Self.key(date, calendar: calendar), default: 0] += amount
    }

    /// A stretch of a chapter heard: it carries the reach on when it starts within what was already heard that day, so
    /// the reach only grows by listening from the start.
    mutating func hear(_ chapter: String, _ heard: ClosedRange<Double>, at date: Date, calendar: Calendar) {
        let day = Self.key(date, calendar: calendar)
        let current = reach[day]?[chapter] ?? 0
        guard heard.lowerBound <= current + Self.join, heard.upperBound > current else { return }
        reach[day, default: [:]][chapter] = heard.upperBound
    }

    func seconds(on date: Date, calendar: Calendar) -> TimeInterval {
        seconds[Self.key(date, calendar: calendar)] ?? 0
    }

    func reach(_ chapter: String, on date: Date, calendar: Calendar) -> Double {
        reach[Self.key(date, calendar: calendar)]?[chapter] ?? 0
    }

    /// The day against the goal of one chapter: the chapters heard to the end, and the share of the furthest heard of
    /// the others. A day from before the chapters counts its minutes against the ten of then, at most the goal.
    func value(on date: Date, calendar: Calendar, chapters: [GroundingChapter] = GroundingChapter.all) -> Double {
        value(Self.key(date, calendar: calendar), chapters: chapters)
    }

    private func value(_ key: String, chapters: [GroundingChapter]) -> Double {
        guard let heard = reach[key], !heard.isEmpty else { return min((seconds[key] ?? 0) / Self.minutesGoal, 1) }
        var finished = 0.0
        var furthest = 0.0
        for chapter in chapters {
            guard let reach = heard[chapter.id] else { continue }
            if chapter.isFinished(reach) { finished += 1 } else { furthest = max(furthest, chapter.share(reach)) }
        }
        return finished + furthest
    }

    /// The chapters heard to the end on the day.
    func finished(on date: Date, calendar: Calendar, chapters: [GroundingChapter] = GroundingChapter.all) -> [GroundingChapter] {
        let heard = reach[Self.key(date, calendar: calendar)] ?? [:]
        return chapters.filter { chapter in heard[chapter.id].map(chapter.isFinished) ?? false }
    }

    /// Every day with listening against the goal, for the Grounding page.
    func days(calendar: Calendar, chapters: [GroundingChapter] = GroundingChapter.all) -> [(date: Date, value: Double)] {
        Set(seconds.keys).union(reach.keys)
            .compactMap { key in Self.date(key, calendar: calendar).map { ($0, value(key, chapters: chapters)) } }
            .sorted { $0.date < $1.date }
    }
}
