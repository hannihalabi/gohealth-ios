import Foundation

/**
 Dagens mål under Återhämtning, for the autonomic nervous system: Sömn as before, Grounding as the day's sound heard to
 the end, LPₘ as the minutes with a calm pulse and HRV against the person's own normal. Foundation only, so the tests can run
 it with swiftc (together with PulseMinutes.swift for the pulse readings).
 */

// MARK: - The day

/// Today's goals for recovery as one number. A goal without a measurement is left out instead of counting as nothing
/// done: a night or an HRV that the watch did not measure says nothing about the person. The goals for physical activity
/// count it as nothing, as the phone always measures movement.
struct RecoveryGoalSum: Equatable {
    /// The mean of the measured goals, each at most 1; nil when none is measured.
    let share: Double?
    let reached: Int
    let measured: Int

    /// `progress` is each goal's value against its target, nil without a measurement.
    init(_ progress: [Double?]) {
        let known = progress.compactMap { $0 }
        share = known.isEmpty ? nil : known.reduce(0) { $0 + min($1, 1) } / Double(known.count)
        reached = known.filter { $0 >= 1 }.count
        measured = known.count
    }
}

/// A day's goals for recovery in the month and the year: the same four, in the same order, and the same sum as in Dagens
/// mål.
struct RecoveryResult {
    let date: Date
    /// Each goal's value against its target, nil without a measurement.
    let shares: [Double?]
    /// 0 to 100.
    let score: Double

    /// nil when nothing was measured.
    init?(date: Date, shares: [Double?]) {
        guard let share = RecoveryGoalSum(shares).share else { return nil }
        self.date = date
        self.shares = shares
        score = share * 100
    }

    /// The days' average score and the points each goal gave of it; nil without days.
    static func mean(_ days: [RecoveryResult]) -> (total: Double, points: [Double])? {
        guard let first = days.first else { return nil }
        var points = [Double](repeating: 0, count: first.shares.count)
        for day in days {
            let measured = Double(day.shares.compactMap { $0 }.count)
            for (position, share) in day.shares.enumerated() {
                points[position] += share.map { min($0, 1) * 100 / measured } ?? 0
            }
        }
        let count = Double(days.count)
        return (days.reduce(0) { $0 + $1.score } / count, points.map { $0 / count })
    }

    /// A goal's average share over the days it was measured, each at most 1; nil when it never was.
    static func average(_ position: Int, _ days: [RecoveryResult]) -> Double? {
        let values = days.compactMap { $0.shares[position] }.map { min($0, 1) }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

// MARK: - LPₘ

/// "Low Pulse/minute", shown as LPₘ: the time with a pulse of 40–70 bpm (inclusive), split at midnight. Counted in hours
/// here and shown in minutes, as HPₘ.
enum CalmPulse {
    static let range: ClosedRange<Double> = 40...70
    static let goal = 12.0
    /// The goal as it is shown.
    static let goalMinutes = goal * 60

    /// Each reading holds until the next, at most ten minutes, with one minute for the last reading.
    static func days(_ samples: [PulseSample], calendar: Calendar) -> [Date: Double] {
        let ordered = samples.filter { $0.bpm.isFinite && $0.bpm > 0 }.sorted { $0.date < $1.date }
        var result: [Date: Double] = [:]
        var day = Date.distantPast, end = Date.distantPast
        for (index, sample) in ordered.enumerated() {
            if sample.date >= end {
                day = calendar.startOfDay(for: sample.date)
                end = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
            }
            result[day, default: 0] += 0
            let next = index + 1 < ordered.count ? ordered[index + 1].date : sample.date.addingTimeInterval(60)
            let stop = min(next, sample.date.addingTimeInterval(PulseZones.reach))
            guard range.contains(sample.bpm), stop > sample.date else { continue }
            result[day, default: 0] += min(stop, end).timeIntervalSince(sample.date)
            if stop > end { result[end, default: 0] += stop.timeIntervalSince(end) }
        }
        return result.mapValues { $0 / 3600 }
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

/// What Grounding is on a day: a chapter of the Stoics or white noise. The app chooses one for each day, and the day's
/// goal is to hear it.
enum GroundingSound: String, CaseIterable {
    case stoic, noise

    /// The app's choice for a day, the same on every look: each pair of days has one of each in an order that varies, so
    /// neither comes more than two days in a row.
    static func choice(on date: Date, calendar: Calendar) -> GroundingSound {
        let day = number(date, calendar: calendar)
        var mix = UInt64(day / 2) &* 0x9E37_79B9_7F4A_7C15
        mix = (mix ^ (mix >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mix ^= mix >> 27
        return (day % 2 == 0) == (mix & 1 == 0) ? .noise : .stoic
    }

    /// Days since 1 March of the year 0 by the date alone, so the time zone and the hour never move the choice.
    private static func number(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let month = parts.month ?? 1, year = (parts.year ?? 0) - (month <= 2 ? 1 : 0)
        return 365 * year + year / 4 - year / 100 + year / 400 + (153 * ((month + 9) % 12) + 2) / 5 + (parts.day ?? 1) - 1
    }
}

/// One sound of Grounding's. Nine are the chapters of "Stoicism morning discipline": an intro, seven principles and a
/// closing, in English, in the files grounding-01.m4a and on in the app's GroundingAudio folder; the tenth is ten minutes
/// of white noise. The lengths are the files'.
struct GroundingChapter: Identifiable, Equatable {
    /// 1 to 9, in the order of the series; 0 for the white noise.
    let number: Int
    let title: String
    /// The title in the recording.
    let original: String
    let duration: TimeInterval

    var sound: GroundingSound { number == 0 ? .noise : .stoic }
    var id: String { sound == .noise ? "white-noise" : String(format: "kapitel-%02d", number) }
    var file: String { sound == .noise ? "white-noise" : String(format: "grounding-%02d", number) }

    /// Seconds before the end that still count as heard to the end: the last look at the player comes up to half a
    /// second before it, and every chapter ends in a pause.
    static let endSlack: TimeInterval = 3

    func isFinished(_ reach: Double) -> Bool { reach >= duration - Self.endSlack }

    /// How much of the chapter `reach` is, 0 to 1.
    func share(_ reach: Double) -> Double { min(max(reach / duration, 0), 1) }

    static let whiteNoise = GroundingChapter(number: 0, title: "White noise", original: "White noise", duration: 600)

    /// The Stoics' chapters.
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

/// Listening per day, by the day's date as "2026-12-15" in the phone's calendar: the seconds, how far into each sound the
/// listening reached without a gap, and what the app chose. The goal is the day's choice heard from start to end: a
/// chapter, or the white noise.
struct ListeningDays: Codable, Equatable {
    private(set) var seconds: [String: Double] = [:]
    /// Seconds into each sound, by day and then by its id.
    private(set) var reach: [String: [String: Double]] = [:]
    /// The app's choice on each day with listening since there was a choice, as `GroundingSound`'s name. Kept, so another
    /// way to choose never changes a day that was.
    private(set) var choices: [String: String] = [:]

    /// The furthest a look may start past what was heard and still carry on from it: a look at the player that came
    /// late.
    static let join: TimeInterval = 5
    /// The goal before the chapters, ten minutes; days from then count by it.
    private static let minutesGoal: TimeInterval = 10 * 60

    init(seconds: [String: Double] = [:], reach: [String: [String: Double]] = [:], choices: [String: String] = [:]) {
        self.seconds = seconds
        self.reach = reach
        self.choices = choices
    }

    /// Also what was saved before the chapters, with the seconds alone, and before the choice.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        seconds = try container.decodeIfPresent([String: Double].self, forKey: .seconds) ?? [:]
        reach = try container.decodeIfPresent([String: [String: Double]].self, forKey: .reach) ?? [:]
        choices = try container.decodeIfPresent([String: String].self, forKey: .choices) ?? [:]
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

    /// What the day's goal is to hear: the choice kept for the day; a chapter on a day begun before there was a choice;
    /// otherwise the app's choice.
    func choice(on date: Date, calendar: Calendar) -> GroundingSound {
        let day = Self.key(date, calendar: calendar)
        if let kept = choices[day].flatMap(GroundingSound.init) { return kept }
        return seconds[day] != nil || reach[day] != nil ? .stoic : GroundingSound.choice(on: date, calendar: calendar)
    }

    /// Settles the day's choice, from its first listening on.
    mutating func settle(_ choice: GroundingSound, on date: Date, calendar: Calendar) {
        let day = Self.key(date, calendar: calendar)
        if choices[day] == nil { choices[day] = choice.rawValue }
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

    /// The day against its goal. White noise: how much of it is heard. The Stoics: the chapters heard to the end, and the
    /// share of the furthest heard of the others. What was not the day's choice does not count. A day from before the
    /// chapters counts its minutes against the ten of then, at most the goal.
    func value(on date: Date, calendar: Calendar, chapters: [GroundingChapter] = GroundingChapter.all) -> Double {
        value(Self.key(date, calendar: calendar), chapters: chapters)
    }

    private func value(_ key: String, chapters: [GroundingChapter]) -> Double {
        if choices[key] == GroundingSound.noise.rawValue {
            let heard = reach[key]?[GroundingChapter.whiteNoise.id] ?? 0
            return GroundingChapter.whiteNoise.isFinished(heard) ? 1 : GroundingChapter.whiteNoise.share(heard)
        }
        guard let heard = reach[key], !heard.isEmpty else {
            return choices[key] == nil ? min((seconds[key] ?? 0) / Self.minutesGoal, 1) : 0
        }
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
