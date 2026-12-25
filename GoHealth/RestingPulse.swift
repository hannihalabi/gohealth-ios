import Foundation

/**
 Vilopuls as two values, because they answer different questions. Nattpuls is the mean pulse while asleep in the night
 that ended that morning: a late meal, alcohol, stress and an infection on its way show there. Dagspuls is the calmest half
 hour of the day awake: it follows fitness and how much the day asked for. Apple Hälsa has one value a day, and the watches
 make it differently (Garmin from the calmest half hour of the whole day, which is usually asleep), so both are worked
 out here from the pulse itself. Foundation only, so the tests can run it with swiftc.
 */
enum RestingPulse: String, CaseIterable, Identifiable {
    case night, day

    var id: Self { self }

    var title: String { self == .night ? "Nattpuls" : "Dagspuls" }

    /// What VoiceOver says.
    var spoken: String { self == .night ? "Vilopuls på natten" : "Vilopuls på dagen" }

    /// What it is, in a sentence.
    var meaning: String {
        self == .night ? "Snittpulsen medan du sover." : "Den lugnaste halvtimmen medan du är vaken."
    }

    /// The least a calm half hour is measured from, and the longest it may take to collect it from sparse readings.
    static let calm: TimeInterval = 30 * 60, spread: TimeInterval = 90 * 60
    /// A day needs this much pulse to have a calmest half hour worth the name; the day that is under way a little less.
    static let leastDay: TimeInterval = 3 * 3600, leastToday: TimeInterval = 3600
    /// The fewest readings a night is judged from, and the least time they hold together.
    static let leastNight = 5, leastAsleep: TimeInterval = 30 * 60
}

/// Nattpuls by the morning the night ended, and Dagspuls by its day, both keyed by the start of the day.
struct RestingPulseDays: Equatable {
    var night: [Date: Double] = [:]
    var day: [Date: Double] = [:]

    subscript(_ kind: RestingPulse) -> [Date: Double] { kind == .night ? night : day }

    /// The value for today, or else yesterday's; nothing older is said to be now.
    func latest(_ kind: RestingPulse, now: Date, calendar: Calendar) -> (value: Double, day: Date)? {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        return [today, yesterday].lazy.compactMap { day in self[kind][day].map { ($0, day) } }.first
    }

    /// Dagspuls of the days that are over. The calmest half hour of a day under way may still be ahead, so in the morning it
    /// would look high beside whole days.
    func finishedDays(now: Date, calendar: Calendar) -> [Date: Double] {
        let today = calendar.startOfDay(for: now)
        return day.filter { $0.key < today }
    }

    /// The person's own normal before a day: the mean of up to thirty days before it, after four.
    func normal(_ kind: RestingPulse, before day: Date, calendar: Calendar) -> Double? {
        guard let first = calendar.date(byAdding: .day, value: -30, to: day) else { return nil }
        let values = self[kind].filter { $0.key >= first && $0.key < day }.map(\.value)
        return values.count >= 4 ? values.reduce(0, +) / Double(values.count) : nil
    }
}

extension SleepNight {
    /// The night itself, in time order: the longest run of sleep without two hours awake in it. A nap the afternoon before
    /// is kept with the same morning (see `SleepNights.wakeDay`) but is not the night.
    var mainSleep: [DateInterval] {
        var runs: [[DateInterval]] = []
        for segment in segments.filter(\.stage.isAsleep).sorted(by: { $0.start < $1.start }) where segment.end > segment.start {
            guard let last = runs.last?.last, segment.start.timeIntervalSince(last.end) < 2 * 3600 else {
                runs.append([DateInterval(start: segment.start, end: segment.end)])
                continue
            }
            if segment.start <= last.end {
                runs[runs.count - 1][runs[runs.count - 1].count - 1] = DateInterval(start: last.start, end: max(last.end, segment.end))
            } else {
                runs[runs.count - 1].append(DateInterval(start: segment.start, end: segment.end))
            }
        }
        func asleep(_ run: [DateInterval]) -> TimeInterval { run.reduce(0) { $0 + $1.duration } }
        return runs.max { asleep($0) < asleep($1) } ?? []
    }
}

enum RestingPulseLog {
    /// Both values for the last `lookback` days, from a whole history, newest first as Apple Hälsa gives it, and the nights.
    static func make<Reading>(newestFirst readings: [Reading], nights: [SleepNight], now: Date, lookback: Int = 370,
                              calendar: Calendar, date: (Reading) -> Date, bpm: (Reading) -> Double) -> RestingPulseDays {
        let today = calendar.startOfDay(for: now)
        func day(_ start: Date, _ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: start) ?? start }
        /// Oldest first, from `start` up to `end`.
        func samples(_ start: Date, _ end: Date) -> [PulseSample] {
            PulseHistory.slice(readings, from: start, to: end, date: date).reversed()
                .map { PulseSample(date: date($0), bpm: bpm($0)) }.filter { $0.bpm.isFinite && $0.bpm > 0 }
        }

        let first = day(today, -lookback)
        var asleep: [Date: [DateInterval]] = [:], main: [Date: [DateInterval]] = [:]
        for night in nights where night.wakeDay >= first {
            let wakeDay = calendar.startOfDay(for: night.wakeDay)
            main[wakeDay] = night.mainSleep
            asleep[wakeDay] = night.segments.filter(\.stage.isAsleep).map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        }

        var result = RestingPulseDays()
        for (wakeDay, sleep) in main {
            guard let start = sleep.first?.start, let end = sleep.last?.end else { continue }
            result.night[wakeDay] = night(samples(start, end), asleep: sleep)
        }
        for back in 0...lookback {
            let date = day(today, -back), next = day(date, 1)
            // From waking to falling asleep. Where the watch was off for a night, only the hours when most people are up.
            let start = main[date]?.last?.end ?? date.addingTimeInterval(9 * 3600)
            let end = main[next]?.first?.start ?? (back == 0 ? now : date.addingTimeInterval(21 * 3600))
            guard start < end else { continue }
            let naps = (asleep[date] ?? []) + (asleep[next] ?? [])
            let awake = samples(start, end).filter { sample in !naps.contains { $0.start <= sample.date && sample.date < $0.end } }
            result.day[date] = calmest(awake, until: end, least: back == 0 ? RestingPulse.leastToday : RestingPulse.leastDay)
        }
        return result
    }

    /// The mean pulse asleep. A reading holds until the next one, for at most ten minutes, and only while asleep, so a wakeful
    /// hour or a watch that measures more often now and then does not weigh in.
    static func night(_ samples: [PulseSample], asleep: [DateInterval]) -> Double? {
        var seconds = 0.0, sum = 0.0, count = 0, part = 0
        for (index, sample) in samples.enumerated() {
            while part < asleep.count, asleep[part].end <= sample.date { part += 1 }
            guard part < asleep.count else { break }
            guard asleep[part].start <= sample.date else { continue }
            let next = index + 1 < samples.count ? samples[index + 1].date : asleep[part].end
            let held = min(next, sample.date.addingTimeInterval(PulseZones.reach), asleep[part].end).timeIntervalSince(sample.date)
            guard held > 0 else { continue }
            seconds += held
            sum += held * sample.bpm
            count += 1
        }
        return count >= RestingPulse.leastNight && seconds >= RestingPulse.leastAsleep ? sum / seconds : nil
    }

    /// The lowest mean over half an hour of pulse in a row. Readings far apart may take up to an hour and a half to add up
    /// to it. nil with less than `least` measured.
    static func calmest(_ samples: [PulseSample], until end: Date, least: TimeInterval) -> Double? {
        // How long each reading holds, summed up from the start, so any stretch is a difference.
        var held = [0.0], beats = [0.0]
        held.reserveCapacity(samples.count + 1)
        beats.reserveCapacity(samples.count + 1)
        for (index, sample) in samples.enumerated() {
            let next = index + 1 < samples.count ? samples[index + 1].date : end
            let seconds = min(max(next.timeIntervalSince(sample.date), 0), PulseZones.reach)
            held.append(held[index] + seconds)
            beats.append(beats[index] + seconds * sample.bpm)
        }
        guard let measured = held.last, measured >= least else { return nil }
        var lowest: Double?, last = 0
        for start in samples.indices {
            while last < samples.count, held[last + 1] - held[start] < RestingPulse.calm { last += 1 }
            guard last < samples.count else { break }
            // The last reading counts only for what is missing up to the half hour.
            let over = held[last + 1] - held[start] - RestingPulse.calm
            let finish = samples[last].date.addingTimeInterval(held[last + 1] - held[last] - over)
            guard finish.timeIntervalSince(samples[start].date) <= RestingPulse.spread else { continue }
            let mean = (beats[last + 1] - beats[start] - over * samples[last].bpm) / RestingPulse.calm
            lowest = min(lowest ?? mean, mean)
        }
        return lowest
    }
}
