import Foundation
import HealthKit
import Combine

struct PortalQuantityDefinition {
    let id: String
    let title: String
    let type: HKQuantityType
    let unit: HKUnit
    let unitLabel: String
    let cumulative: Bool
}
struct HealthReading: Identifiable {
    let id: String
    let section: String
    let title: String
    let icon: String
    let value: String
    let unit: String
    let detail: String
}

struct HeartRateReading: Identifiable {
    let id: UUID
    let date: Date
    let beatsPerMinute: Double
    let source: String
}

struct StepDay: Identifiable {
    let date: Date
    let count: Double
    var id: Date { date }
}

struct MetricHistoryEntry: Identifiable {
    let id: String
    let date: Date
    let value: String
    let detail: String
    var numericValue: Double? = nil
}

struct WorkoutReading: Identifiable {
    let id: UUID
    let title: String
    let detail: String
    /// For the activity charts; nil where the workout did not say.
    var start: Date? = nil
    var minutes: Double? = nil
    var kilometers: Double? = nil
    var symbol = "figure.mixed.cardio"
}

@MainActor
final class HealthStore: ObservableObject {
    @Published var metricHistory: [String: [MetricHistoryEntry]] = [:] { didSet { kept = [:] } }
    @Published var metricHistoryErrors: [String: String] = [:]
    @Published var readings: [HealthReading] = []
    /// Newest first, all that Apple Hälsa has; `pulse(from:to:)` finds a part of it.
    @Published var heartRateHistory: [HeartRateReading] = [] { didSet { kept = [:] } }
    @Published var heartRateHistoryError: String?
    @Published var restingHeartRateHistory: [HeartRateReading] = [] { didSet { kept = [:] } }
    @Published var restingHeartRateHistoryError: String?
    @Published var stepHistory: [StepDay] = [] { didSet { kept = [:] } }
    @Published var stepHistoryError: String?
    @Published var workouts: [WorkoutReading] = [] { didSet { kept = [:] } }
    /// The nights with their sleep stages, newest first, read on this iPhone only.
    @Published var sleepNights: [SleepNight] = [] { didSet { kept = [:] } }
    @Published var isLoading = false
    @Published var message = "Hämtar mätningar från Apple Hälsa…"

    var onMeasurementsChanged: (() -> Void)?
    var portalQuantityDefinitions: [PortalQuantityDefinition] {
        latestMetrics.map { .init(id: $0.id, title: $0.title, type: $0.type, unit: $0.unit, unitLabel: $0.unitLabel, cumulative: false) }
        + dailyMetrics.map { .init(id: $0.id, title: $0.title, type: $0.type, unit: $0.unit, unitLabel: $0.unitLabel, cumulative: true) }
    }
    var portalSampleTypes: [HKSampleType] { readTypes.compactMap { $0 as? HKSampleType } }
    let isBeta: Bool
    private let store = HKHealthStore()
    private let sleepType = HKCategoryType(.sleepAnalysis)
    private let workoutType = HKWorkoutType.workoutType()
    private var refreshPending = false
    /// What the pages have worked out from the measurements above, until one of them changes.
    private var kept: [String: Any] = [:]

    init(isBeta: Bool = false) {
        self.isBeta = isBeta
        if isBeta { loadBetaData() }
    }

    /// The result of `make`, worked out once and kept until a measurement changes or the day turns. `name` says what it
    /// is, with anything else it depends on, such as the age.
    func keep<Value>(_ name: String, _ make: () -> Value) -> Value {
        let key = "\(name) \(Calendar.current.startOfDay(for: .now).timeIntervalSince1970)"
        // In two steps, as a value can itself be nil: a goal without a measurement today.
        if let found = kept[key], let value = found as? Value { return value }
        let value = make()
        kept[key] = value
        return value
    }

    /// Nattpuls and Dagspuls of every day in the last year, worked out from the pulse and the nights.
    func restingPulse() -> RestingPulseDays {
        keep("resting pulse") {
            RestingPulseLog.make(newestFirst: heartRateHistory, nights: sleepNights, now: .now, calendar: .current,
                                 date: \.date, bpm: \.beatsPerMinute)
        }
    }

    /// The pulse readings from `start` up to `end`, newest first.
    func pulse(from start: Date, to end: Date) -> [PulseSample] {
        PulseHistory.slice(heartRateHistory, from: start, to: end, date: \.date)
            .map { PulseSample(date: $0.date, bpm: $0.beatsPerMinute) }
    }

    /// The pulse minutes of every day with a pulse, keyed by the start of the day.
    func pulseMinutesByDay(age: Int?) -> [Date: Double] {
        keep("pulse minutes \(age ?? 0)") {
            PulseMinutesLog.days(newestFirst: heartRateHistory, zones: PulseZones(age: age), calendar: .current) {
                PulseSample(date: $0.date, bpm: $0.beatsPerMinute)
            }
        }
    }

    func calmHoursByDay() -> [Date: Double] {
        keep("calm days") {
            CalmPulse.days(heartRateHistory.map { PulseSample(date: $0.date, bpm: $0.beatsPerMinute) },
                           calendar: .current)
        }
    }

    /// The pulse Apple Hälsa has for a stretch of time right now, also what came after the history was read; oldest first.
    func freshPulse(from start: Date, to end: Date) async -> [PulseSample] {
        guard !isBeta, HKHealthStore.isHealthDataAvailable() else { return pulse(from: start, to: end).reversed() }
        return await withCheckedContinuation { continuation in
            store.execute(HKSampleQuery(sampleType: HKQuantityType(.heartRate),
                                        predicate: HKQuery.predicateForSamples(withStart: start, end: end),
                                        limit: HKObjectQueryNoLimit,
                                        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]) { _, samples, _ in
                let unit = HKUnit.count().unitDivided(by: .minute())
                continuation.resume(returning: (samples ?? []).compactMap { $0 as? HKQuantitySample }
                    .map { PulseSample(date: $0.endDate, bpm: $0.quantity.doubleValue(for: unit)) })
            })
        }
    }

    /// One-minute walking/running distance buckets over the chosen day or workout, using HealthKit's cumulative statistics.
    func pulseDistanceIntervals(from start: Date, to end: Date) async throws -> [PulseDistanceInterval] {
        let end = min(end, Date())
        guard end > start else { return [] }
        if isBeta {
            return workouts.filter { ["figure.walk", "figure.run", "figure.hiking"].contains($0.symbol) }.flatMap { workout -> [PulseDistanceInterval] in
                guard let begin = workout.start, let minutes = workout.minutes, minutes > 0,
                      let kilometers = workout.kilometers, kilometers > 0 else { return [] }
                let finish = begin.addingTimeInterval(minutes * 60)
                let first = max(begin, start), last = min(finish, end)
                guard first < last else { return [] }
                return stride(from: 0.0, to: last.timeIntervalSince(first), by: 60).map { offset in
                    let from = first.addingTimeInterval(offset), to = min(last, from.addingTimeInterval(60))
                    return PulseDistanceInterval(start: from, end: to,
                                                 meters: kilometers * 1000 * to.timeIntervalSince(from) / (minutes * 60))
                }
            }.sorted { $0.start < $1.start }
        }
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let type = HKQuantityType(.distanceWalkingRunning)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(quantityType: type,
                quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: end),
                options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(minute: 1))
            query.initialResultsHandler = { _, collection, error in
                if let error, !self.isNoData(error) { continuation.resume(throwing: error); return }
                var intervals: [PulseDistanceInterval] = []
                collection?.enumerateStatistics(from: start, to: end) { part, _ in
                    let from = max(start, part.startDate), to = min(end, part.endDate)
                    guard from < to, let quantity = part.sumQuantity() else { return }
                    let meters = quantity.doubleValue(for: .meter())
                    if meters > 0 { intervals.append(.init(start: from, end: to, meters: meters)) }
                }
                continuation.resume(returning: intervals)
            }
            store.execute(query)
        }
    }

    // In-memory fixtures only. These never read HealthKit or upload to an account.
    private func loadBetaData(now: Date = Date()) {
        guard isBeta else { return }
        let calendar = Calendar.current
        let wave = [0.0, -0.4, 0.3, -0.7, 0.5, -0.2, 0.8]
        func date(_ daysAgo: Int) -> Date {
            calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        }
        func day(_ daysAgo: Int) -> Date { calendar.startOfDay(for: date(daysAgo)) }
        func variation(_ daysAgo: Int) -> Double {
            wave[daysAgo % wave.count] - Double(daysAgo) * 0.015
        }
        let quantities: [String: (base: Double, amplitude: Double)] = [
            "heart-rate": (62, 12), "resting-heart-rate": (59, 4), "hrv": (57, 14),
            "respiratory-rate": (15.2, 1.2), "oxygen": (0.98, 0.015),
            "fev1": (3.25, 0.15), "fvc": (4.12, 0.18), "pef": (500, 35),
            "vo2-max": (42.4, 1.6), "weight": (76.4, 0.8), "temperature": (36.7, 0.3),
            "steps": (8432, 3200), "distance": (6.2, 2.2),
            "active-energy": (534, 180), "flights": (9, 5)
        ]
        func value(_ id: String, _ daysAgo: Int) -> Double {
            guard let quantity = quantities[id] else { return 0 }
            // The body answers the day before: after an active day HRV dips and the resting pulse rises.
            let yesterday = wave[(daysAgo + 1) % wave.count] * 0.8
            switch id {
            case "hrv": return quantity.base + (-yesterday - Double(daysAgo) * 0.015) * quantity.amplitude
            case "resting-heart-rate": return quantity.base + (yesterday - Double(daysAgo) * 0.015) * quantity.amplitude
            default: return quantity.base + variation(daysAgo) * quantity.amplitude
            }
        }
        metricHistoryErrors = [:]
        heartRateHistoryError = nil
        restingHeartRateHistoryError = nil
        stepHistoryError = nil
        var histories: [String: [MetricHistoryEntry]] = [:]
        for metric in latestMetrics {
            histories[metric.id] = (0..<30).map { offset in
                let number = value(metric.id, offset)
                return MetricHistoryEntry(id: "beta-\(metric.id)-\(offset)", date: date(offset),
                                          value: metric.transform(number), detail: "Testdata · Betaprofil",
                                          numericValue: number)
            }
        }
        for metric in dailyMetrics {
            histories[metric.id] = (0..<30).map { offset in
                // Floors are whole, as Apple Hälsa counts them.
                let number = metric.id == "flights" ? value(metric.id, offset).rounded() : value(metric.id, offset)
                return MetricHistoryEntry(id: "beta-\(metric.id)-\(offset)", date: day(offset),
                                          value: metric.transform(number), detail: "Testdata · Dagssumma",
                                          numericValue: number)
            }
        }
        // Active energy a year back like the steps below: light in winter, more in summer, most on the July holiday.
        histories["active-energy", default: []] += (30..<365).map { offset in
            let date = day(offset)
            let yearDay = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
            let noise = sin(Double(offset) * 7.31)
            var kilocalories = 450 + cos(Double(yearDay - 196) / 365 * 2 * .pi) * 110
                + wave[offset % wave.count] * 140 + noise * 70
            if (190...201).contains(yearDay) { kilocalories = max(kilocalories, 560 + noise * 50 + Double(offset % 5) * 30) }
            if yearDay == 197 { kilocalories = 1_020 }
            kilocalories = max(kilocalories, 120).rounded()
            return MetricHistoryEntry(id: "beta-active-energy-\(offset)", date: date, value: integer(kilocalories),
                                      detail: "Testdata · Dagssumma", numericValue: kilocalories)
        }
        // Walking and running distance a year back the same way, in tenths of a kilometre.
        histories["distance", default: []] += (30..<365).map { offset in
            let date = day(offset)
            let yearDay = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
            let noise = sin(Double(offset) * 5.17)
            var kilometers = 5.9 + cos(Double(yearDay - 196) / 365 * 2 * .pi) * 1.4
                + wave[offset % wave.count] * 1.6 + noise * 0.8
            if (190...201).contains(yearDay) { kilometers = max(kilometers, 8.6 + noise * 0.6 + Double(offset % 5) * 0.35) }
            if yearDay == 197 { kilometers = 16.2 }
            kilometers = (max(kilometers, 1.2) * 10).rounded() / 10
            return MetricHistoryEntry(id: "beta-distance-\(offset)", date: date, value: oneDecimal(kilometers),
                                      detail: "Testdata · Dagssumma", numericValue: kilometers)
        }
        // Floors a year back the same way; on the July holiday a day in the mountains.
        histories["flights", default: []] += (30..<365).map { offset in
            let date = day(offset)
            let yearDay = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
            let noise = sin(Double(offset) * 3.71)
            var floors = 8 + cos(Double(yearDay - 196) / 365 * 2 * .pi) * 2 + wave[offset % wave.count] * 4 + noise * 2
            if (190...201).contains(yearDay) { floors = max(floors, 12 + noise * 2 + Double(offset % 4)) }
            if yearDay == 197 { floors = 64 }
            floors = max(floors, 0).rounded()
            return MetricHistoryEntry(id: "beta-flights-\(offset)", date: date, value: integer(floors),
                                      detail: "Testdata · Dagssumma", numericValue: floors)
        }
        // A year of test nights in sleep cycles: deep sleep early, REM late, a few short wake-ups. Now and then a short
        // night that ends before the last cycles, with most of its REM, more often in spring and in autumn.
        sleepNights = (0..<365).map { offset -> SleepNight in
            let wake = day(offset)
            let evening = calendar.date(byAdding: .day, value: -1, to: wake) ?? wake
            let recent = offset < 30
            let yearDay = calendar.ordinality(of: .day, in: .year, for: wake) ?? 1
            let noise = sin(Double(offset) * 7.31), swing = recent ? variation(offset) : wave[offset % wave.count]
            var time = calendar.date(bySettingHour: 23, minute: 20, second: 0, of: evening)?
                .addingTimeInterval((swing + (recent ? 0 : noise * 0.5)) * 25 * 60) ?? evening
            let scale = recent ? (offset < 8 ? 0.9 : 1.04) + swing * 0.05 : 1.0 + swing * 0.05 + noise * 0.04
            // How many of the five cycles are slept.
            let restless = 0.5 - 0.5 * cos(Double(yearDay) / 365 * 4 * .pi)
            // The night after a dinner with wine is a cycle shorter.
            let cycles = recent
                ? (offset % 9 == 6 ? 3 : offset % 7 == 4 || NutritionSamples.hadWine(daysAgo: offset + 1) ? 4 : 5)
                : (noise > 0.96 - restless * 1.1 ? 3 : noise > 0.70 - restless * 1.2 ? 4 : 5)
            var segments: [SleepSegment] = []
            func add(_ minutes: Double, _ stage: SleepStage) {
                guard minutes > 0 else { return }
                let end = time.addingTimeInterval(minutes * 60 * (stage == .awake ? 1 : scale))
                segments.append(SleepSegment(start: time, end: end, stage: stage))
                time = end
            }
            add(16, .light)
            for (cycle, parts) in [(52.0, 10.0), (38, 18), (20, 24), (8, 30), (0, 34)].prefix(cycles).enumerated() {
                add(parts.0, .deep)
                add(34, .light)
                add(parts.1, .rem)
                if cycle == 1 || (cycle == 3 && offset % 3 == 0) { add(offset % 4 == 0 ? 9 : 4, .awake) }
                if cycle == 0 && cycles < 5 { add(cycles == 4 ? 22 : 34, .awake); add(6, .light) }
            }
            return SleepNight(wakeDay: wake, segments: segments, source: "Testdata")
        }
        histories["sleep"] = sleepNights.map { night in
            let hours = night.asleep / 3600
            return MetricHistoryEntry(id: "beta-sleep-\(night.wakeDay.timeIntervalSince1970)", date: night.wakeDay,
                                      value: oneDecimal(hours), detail: "Testdata · Sovtid", numericValue: hours)
        }
        histories["fev1-fvc"] = (0..<30).map { offset in
            let percent = value("fev1", offset) / value("fvc", offset) * 100
            return MetricHistoryEntry(id: "beta-fev1-fvc-\(offset)", date: date(offset), value: oneDecimal(percent),
                                      detail: "Testdata · Beräknad FEV₁/FVC", numericValue: percent)
        }
        metricHistory = histories
        restingHeartRateHistory = (0..<30).map { offset in
            HeartRateReading(id: UUID(), date: date(offset), beatsPerMinute: value("resting-heart-rate", offset),
                             source: "Testdata · Betaprofil")
        }
        // Before the last thirty days a year of steps: a light winter, a stronger summer and twelve days of holiday
        // walking in July, so the bests and the longest streak have something to show.
        let olderSteps = (30..<365).map { offset -> StepDay in
            let date = day(offset)
            let yearDay = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
            let season = cos(Double(yearDay - 196) / 365 * 2 * .pi)
            let noise = sin(Double(offset) * 12.9898)
            var steps = 7_900 + season * 1_900 + wave[offset % wave.count] * 2_200 + noise * 1_100
            if (190...201).contains(yearDay) { steps = max(steps, 11_300 + noise * 700 + Double(offset % 5) * 450) }
            if yearDay == 197 { steps = 21_340 }
            return StepDay(date: date, count: max(steps, 1_800).rounded())
        }
        stepHistory = (0..<30).map { StepDay(date: day($0), count: value("steps", $0)) } + olderSteps
        readings = latestMetrics.map { metric in
            HealthReading(id: metric.id, section: metric.section, title: metric.title, icon: metric.icon,
                          value: histories[metric.id]?.first?.value ?? "—", unit: metric.unitLabel,
                          detail: "Testdata · \(now.formatted(date: .abbreviated, time: .shortened)) · Visa historik")
        } + dailyMetrics.map { metric in
            HealthReading(id: metric.id, section: "Aktivitet idag", title: metric.title, icon: metric.icon,
                          value: histories[metric.id]?.first?.value ?? "—", unit: metric.unitLabel,
                          detail: "Testdata · Idag · Visa historik")
        }
        readings.append(HealthReading(id: "sleep", section: "Sömn", title: "Registrerad sömn", icon: "moon.fill",
                                      value: histories["sleep"]?.first?.value ?? "—", unit: "timmar",
                                      detail: "Testdata · Natten \(SleepNights.shortName(wakeDay: day(0), calendar: calendar)) · Visa historik"))
        readings.append(HealthReading(id: "fev1-fvc", section: "Lungfunktion", title: "FEV₁/FVC", icon: "lungs.fill",
                                      value: histories["fev1-fvc"]?.first?.value ?? "—", unit: "%",
                                      detail: "Testdata · Beräknad kvot · Visa historik"))
        // Seventeen weeks of workouts, Monday first: a run on Tuesday that gets longer and quicker, strength on
        // Thursday, a ride on Saturday and on Sunday a walk or, every other week, a long run. Two light weeks break the
        // streak, so the one going now is a week short of the record. This morning a short quick run: a new best pace.
        var isoWeeks = Calendar(identifier: .iso8601)
        isoWeeks.timeZone = calendar.timeZone
        let monday = isoWeeks.dateInterval(of: .weekOfYear, for: now)?.start ?? day(0)
        var sessions: [WorkoutReading] = []
        func workout(_ title: String, _ symbol: String, weeksAgo: Int, weekday: Int, hour: Double, minutes: Double,
                     kilometers: Double? = nil) {
            guard let day = calendar.date(byAdding: .day, value: weekday - 7 * weeksAgo, to: monday) else { return }
            let start = day.addingTimeInterval(hour * 3600)
            guard start.addingTimeInterval(minutes * 60) <= now else { return }
            let summary = ["\(integer(minutes)) min", kilometers.map { "\(oneDecimal($0)) km" }].compactMap { $0 }
            sessions.append(WorkoutReading(id: UUID(), title: title,
                                           detail: "\(start.formatted(date: .abbreviated, time: .shortened)) · \(summary.joined(separator: " · ")) · Testdata",
                                           start: start, minutes: minutes, kilometers: kilometers, symbol: symbol))
        }
        for weeksAgo in 0..<17 {
            let progress = Double(16 - weeksAgo)
            let swing = wave[weeksAgo % wave.count]
            if weeksAgo == 6 {
                workout("Promenad", "figure.walk", weeksAgo: 6, weekday: 6, hour: 11, minutes: 40, kilometers: 3.3)
                continue
            }
            let kilometers = 4.6 + progress * 0.09 + swing * 0.3
            workout("Löpning", "figure.run", weeksAgo: weeksAgo, weekday: 1, hour: 17.5,
                    minutes: kilometers * (6.55 - progress * 0.042 + swing * 0.06), kilometers: kilometers)
            guard weeksAgo != 10 else { continue }
            workout("Styrketräning", "figure.strengthtraining.traditional", weeksAgo: weeksAgo, weekday: 3, hour: 18,
                    minutes: 42 + swing * 6)
            workout("Cykling", "figure.outdoor.cycle", weeksAgo: weeksAgo, weekday: 5, hour: 10, minutes: 62 + swing * 12,
                    kilometers: 21 + swing * 4 + progress * 0.25)
            if weeksAgo % 2 == 0 {
                let long = 7.2 + progress * 0.16
                workout("Löpning", "figure.run", weeksAgo: weeksAgo, weekday: 6, hour: 9.5,
                        minutes: long * (6.75 - progress * 0.04), kilometers: long)
            } else {
                workout("Promenad", "figure.walk", weeksAgo: weeksAgo, weekday: 6, hour: 14, minutes: 50 + swing * 6,
                        kilometers: 4.2 + swing * 0.4)
            }
        }
        let weekday = calendar.dateComponents([.day], from: monday, to: day(0)).day ?? 0
        workout("Löpning", "figure.run", weeksAgo: 0, weekday: weekday, hour: 7, minutes: 22, kilometers: 3.9)
        workouts = sessions.sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
        heartRateHistory = betaPulse(now: now, calendar: calendar, workouts: workouts)
        message = "Betaprofil med testvärden och 30 dagars historik."
    }

    /// A year of test pulse, newest first: every two minutes the last two weeks, every twenty seconds during their
    /// workouts, and every ten minutes before that. About 55 asleep,
    /// 65–90 awake, a brisk walk to work on weekdays and up into the zones during each workout, running highest. The
    /// test profile is 36, so a maximum of 184: pulse minutes from 110, twice from 147.
    private func betaPulse(now: Date, calendar: Calendar, workouts: [WorkoutReading]) -> [HeartRateReading] {
        let sessions = Dictionary(grouping: workouts.filter { $0.start != nil && $0.minutes != nil }) {
            calendar.startOfDay(for: $0.start!)
        }
        // The nights as they were slept, oldest first; the pulse is a little higher in those after a dinner with wine.
        let nights = sleepNights.reversed().compactMap { night -> (start: Date, end: Date, rise: Double)? in
            guard let start = night.mainSleep.first?.start, let end = night.mainSleep.last?.end else { return nil }
            let back = calendar.dateComponents([.day], from: night.wakeDay, to: calendar.startOfDay(for: now)).day ?? 0
            return (start, end, NutritionSamples.hadWine(daysAgo: back + 1) ? 6 : 0)
        }
        var night = 0
        var readings: [HeartRateReading] = []
        readings.reserveCapacity(62_000)
        for back in stride(from: 364, through: 0, by: -1) {
            guard let start = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: now)),
                  let end = calendar.date(byAdding: .day, value: 1, to: start) else { continue }
            let step: TimeInterval = back < 14 ? 120 : 600
            let weekday = calendar.component(.weekday, from: start)
            let workday = (2...6).contains(weekday)
            let today = sessions[start] ?? []
            var time = start
            while time < min(end, now) {
                let hour = time.timeIntervalSince(start) / 3600
                let seconds = time.timeIntervalSince1970
                let jitter = sin(seconds / 97) * 3 + sin(seconds / 31) * 2 + sin(seconds / 7.3) * 1.5
                while night < nights.count, nights[night].end <= time { night += 1 }
                let asleep = night < nights.count && nights[night].start <= time
                var bpm = asleep
                    ? 54 + nights[night].rise + 1.5 * sin(Double(back) * 2.3) + jitter * 0.6
                    : 74 + 8 * sin((hour - 9) / 14 * .pi) + jitter * 1.6
                // An evening hour in the sofa.
                if !asleep && (20.5..<21.5).contains(hour) { bpm = 62 + sin(Double(back) * 1.7) + jitter * 0.5 }
                if workday && (7.75..<8.0).contains(hour) { bpm = 116 + jitter }
                for workout in today {
                    guard let begin = workout.start, let minutes = workout.minutes else { continue }
                    let progress = time.timeIntervalSince(begin) / (minutes * 60)
                    guard (0..<1).contains(progress) else { continue }
                    let (steady, top): (Double, Double) = switch workout.symbol {
                    case "figure.run": (150, 164)
                    case "figure.outdoor.cycle": (128, 146)
                    case "figure.strengthtraining.traditional": (112, 138)
                    case "figure.walk": (104, 118)
                    default: (120, 140)
                    }
                    let warm = min(progress / 0.15, 1)
                    bpm = 92 + (steady - 92) * warm + (top - steady) * progress * progress + jitter * 1.4
                    if workout.symbol == "figure.run" && progress > 0.9 { bpm = top + 6 + jitter * 0.6 }
                }
                readings.append(HeartRateReading(id: UUID(), date: time, beatsPerMinute: bpm.rounded(),
                                                 source: "Testdata · Betaprofil"))
                let training = back < 14 && today.contains { workout in
                    guard let begin = workout.start, let minutes = workout.minutes else { return false }
                    return time >= begin && time < begin.addingTimeInterval(minutes * 60)
                }
                time = time.addingTimeInterval(training ? 20 : step)
            }
        }
        return readings.reversed()
    }

    private struct LatestMetric {
        let id: String
        let section: String
        let title: String
        let icon: String
        let type: HKQuantityType
        let unit: HKUnit
        let unitLabel: String
        let transform: (Double) -> String
    }

    private struct DailyMetric {
        let id: String
        let title: String
        let icon: String
        let type: HKQuantityType
        let unit: HKUnit
        let unitLabel: String
        let transform: (Double) -> String
    }

    private var latestMetrics: [LatestMetric] {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        return [
            .init(id: "heart-rate", section: "Hjärta och återhämtning", title: "Senaste puls", icon: "heart.fill", type: HKQuantityType(.heartRate), unit: perMinute, unitLabel: "slag/min", transform: integer),
            .init(id: "resting-heart-rate", section: "Hjärta och återhämtning", title: "Vilopuls", icon: "heart.text.square.fill", type: HKQuantityType(.restingHeartRate), unit: perMinute, unitLabel: "slag/min", transform: integer),
            .init(id: "hrv", section: "Hjärta och återhämtning", title: "HRV", icon: "waveform.path.ecg", type: HKQuantityType(.heartRateVariabilitySDNN), unit: HKUnit.secondUnit(with: .milli), unitLabel: "ms", transform: integer),
            .init(id: "respiratory-rate", section: "Hjärta och återhämtning", title: "Andningsfrekvens", icon: "lungs.fill", type: HKQuantityType(.respiratoryRate), unit: perMinute, unitLabel: "andetag/min", transform: oneDecimal),
            .init(id: "oxygen", section: "Hjärta och återhämtning", title: "Syremättnad", icon: "drop.fill", type: HKQuantityType(.oxygenSaturation), unit: .percent(), unitLabel: "%", transform: { ($0 * 100).formatted(.number.precision(.fractionLength(0))) }),
            .init(id: "fev1", section: "Lungfunktion", title: "FEV₁", icon: "lungs.fill", type: HKQuantityType(.forcedExpiratoryVolume1), unit: .liter(), unitLabel: "L", transform: twoDecimals),
            .init(id: "fvc", section: "Lungfunktion", title: "FVC", icon: "lungs.fill", type: HKQuantityType(.forcedVitalCapacity), unit: .liter(), unitLabel: "L", transform: twoDecimals),
            .init(id: "pef", section: "Lungfunktion", title: "PEF", icon: "wind", type: HKQuantityType(.peakExpiratoryFlowRate), unit: HKUnit.liter().unitDivided(by: .minute()), unitLabel: "L/min", transform: integer),
            .init(id: "vo2-max", section: "Kropp och kondition", title: "VO₂ max", icon: "figure.run", type: HKQuantityType(.vo2Max), unit: HKUnit(from: "ml/kg*min"), unitLabel: "ml/kg/min", transform: oneDecimal),
            .init(id: "weight", section: "Kropp och kondition", title: "Vikt", icon: "scalemass.fill", type: HKQuantityType(.bodyMass), unit: HKUnit.gramUnit(with: .kilo), unitLabel: "kg", transform: oneDecimal),
            .init(id: "temperature", section: "Kropp och kondition", title: "Kroppstemperatur", icon: "thermometer.medium", type: HKQuantityType(.bodyTemperature), unit: .degreeCelsius(), unitLabel: "°C", transform: oneDecimal)
        ]
    }

    private var dailyMetrics: [DailyMetric] {
        [
            .init(id: "steps", title: "Steg", icon: "figure.walk", type: HKQuantityType(.stepCount), unit: .count(), unitLabel: "steg", transform: integer),
            .init(id: "distance", title: "Gång och löpning", icon: "location.fill", type: HKQuantityType(.distanceWalkingRunning), unit: HKUnit.meterUnit(with: .kilo), unitLabel: "km", transform: oneDecimal),
            .init(id: "active-energy", title: "Aktiv energi", icon: "flame.fill", type: HKQuantityType(.activeEnergyBurned), unit: .kilocalorie(), unitLabel: "kcal", transform: integer),
            .init(id: "flights", title: "Trappor", icon: "stairs", type: HKQuantityType(.flightsClimbed), unit: .count(), unitLabel: "våningar", transform: integer)
        ]
    }

    private var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>(latestMetrics.map(\.type) + dailyMetrics.map(\.type) + [sleepType, workoutType])
        if #available(iOS 27.0, *) { types.insert(HKQuantityType(.heartRateVariabilityRMSSD)) }
        return types
    }

    func biologicalSexForBodyFigure() -> HKBiologicalSex? {
        if isBeta { return .male }
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        return try? store.biologicalSex().biologicalSex
    }

    func connect() async {
        if isBeta {
            loadBetaData()
            return
        }
        guard HKHealthStore.isHealthDataAvailable() else {
            message = "Apple Hälsa är inte tillgängligt på den här enheten."
            return
        }
        guard !isLoading else { return }
        isLoading = true
        message = "Hämtar mätningar från Apple Hälsa…"
        defer { isLoading = false }
        do {
            // HealthKit only prompts for types the user has not already answered.
            var dashboardReadTypes = readTypes
            if let biologicalSex = HKObjectType.characteristicType(forIdentifier: .biologicalSex) {
                dashboardReadTypes.insert(biologicalSex)
            }
            try await store.requestAuthorization(toShare: [], read: dashboardReadTypes)
            await readPendingChanges(publishChanges: false)
        } catch {
            message = "Apple Hälsa kunde inte anslutas: " + error.localizedDescription
        }
    }

    func refresh(publishChanges: Bool = true) async {
        if isBeta {
            loadBetaData()
            return
        }
        guard !isBeta, HKHealthStore.isHealthDataAvailable() else { return }
        guard !isLoading else {
            refreshPending = true
            return
        }
        isLoading = true
        message = "Uppdaterar mätningar…"
        defer { isLoading = false }
        await readPendingChanges(publishChanges: publishChanges)
    }

    private func readPendingChanges(publishChanges: Bool) async {
        repeat {
            refreshPending = false
            await readAll()
            if publishChanges { onMeasurementsChanged?() }
        } while refreshPending
    }

    func observeRecoveryChanges(onChange: @escaping @MainActor () -> Void) -> [HKQuery] {
        guard !isBeta else { return [] }
        var types: [HKSampleType] = [HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.restingHeartRate), sleepType, workoutType]
        if #available(iOS 27.0, *) { types.append(HKQuantityType(.heartRateVariabilityRMSSD)) }
        return types.map { type in
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                if error == nil { Task { @MainActor in onChange() } }
                completion()
            }
            store.execute(query)
            return query
        }
    }

    func stopRecoveryObservation(_ queries: [HKQuery]) {
        for query in queries { store.stop(query) }
    }

    // Recovery reads a bounded history automatically. Nothing is sent to a server or logs.
    func recoverySensorData() async throws -> [String: Any] {
        guard !isBeta, HKHealthStore.isHealthDataAvailable() else {
            throw NSError(domain: "GoHealth", code: 1, userInfo: [NSLocalizedDescriptionKey: "Apple Hälsa är inte tillgängligt på den här enheten."])
        }
        let status: HKAuthorizationRequestStatus = try await withCheckedThrowingContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: [], read: readTypes) { status, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: status) }
            }
        }
        if status == .shouldRequest { try await store.requestAuthorization(toShare: [], read: readTypes) }
        let calendar = Calendar.current
        let now = Date()
        let todayMorning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: now)!
        let morning = todayMorning <= now ? todayMorning : calendar.date(byAdding: .day, value: -1, to: todayMorning)!
        let start = calendar.date(byAdding: .day, value: -44, to: morning)!
        let formatter = ISO8601DateFormatter()
        var errors: [String: String] = [:]
        func read(_ type: HKSampleType, key: String) async -> [HKSample] {
            do {
                return try await withCheckedThrowingContinuation { continuation in
                    let query = HKSampleQuery(sampleType: type,
                        predicate: HKQuery.predicateForSamples(withStart: start, end: now),
                        limit: HKObjectQueryNoLimit,
                        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, error in
                        if let error, !self.isNoData(error) { continuation.resume(throwing: error) }
                        else { continuation.resume(returning: samples ?? []) }
                    }
                    store.execute(query)
                }
            } catch { errors[key] = "Mätningarna kunde inte läsas"; return [] }
        }
        func source(_ sample: HKSample) -> [String: Any] {
            let device = sample.device
            let stableDevice = device?.localIdentifier ?? device?.udiDeviceIdentifier ?? ""
            let algorithm = sample.metadata?[HKMetadataKeyAlgorithmVersion] as? String
                ?? (sample.metadata?[HKMetadataKeyAlgorithmVersion] as? NSNumber)?.stringValue
                ?? "unspecified"
            return ["source": sample.sourceRevision.source.name,
                    "sourceIdentifier": sample.sourceRevision.source.bundleIdentifier,
                    "device": stableDevice.isEmpty ? NSNull() : stableDevice as Any,
                    "deviceLabel": device?.model ?? device?.name ?? "Enhet saknas i källdata",
                    "algorithm": algorithm,
                    "sourceVersion": sample.sourceRevision.version ?? "unspecified",
                    "userEntered": sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool ?? false]
        }
        func quantities(_ samples: [HKSample], definition: String, unit: HKUnit, unitLabel: String) -> [[String: Any]] {
            samples.compactMap { sample in
                guard let sample = sample as? HKQuantitySample else { return nil }
                let value = sample.quantity.doubleValue(for: unit)
                guard value.isFinite, value > 0 else { return nil }
                var row = source(sample)
                row.merge(["id": sample.uuid.uuidString, "start": formatter.string(from: sample.startDate),
                           "end": formatter.string(from: sample.endDate), "value": value,
                           "definition": definition, "unit": unitLabel]) { _, new in new }
                return row
            }
        }
        var hrv = quantities(await read(HKQuantityType(.heartRateVariabilitySDNN), key: "hrv"), definition: "SDNN", unit: .secondUnit(with: .milli), unitLabel: "ms")
        if #available(iOS 27.0, *) {
            hrv += quantities(await read(HKQuantityType(.heartRateVariabilityRMSSD), key: "rmssd"), definition: "RMSSD", unit: .secondUnit(with: .milli), unitLabel: "ms")
        }
        let rhr = quantities(await read(HKQuantityType(.restingHeartRate), key: "rhr"), definition: "resting-heart-rate", unit: HKUnit.count().unitDivided(by: .minute()), unitLabel: "beats/min")
        let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue]
        let sleep = await read(sleepType, key: "sleep").compactMap { sample -> [String: Any]? in
            guard let sample = sample as? HKCategorySample, asleep.contains(sample.value), sample.startDate < morning else { return nil }
            var row = source(sample)
            row.merge(["id": sample.uuid.uuidString, "start": formatter.string(from: sample.startDate), "end": formatter.string(from: min(sample.endDate, morning))]) { _, new in new }
            return row
        }
        let workouts = await read(workoutType, key: "workouts").compactMap { sample -> [String: Any]? in
            guard let workout = sample as? HKWorkout, workout.endDate <= now else { return nil }
            var row = source(sample)
            row.merge(["id": workout.uuid.uuidString, "start": formatter.string(from: workout.startDate), "end": formatter.string(from: workout.endDate), "minutes": workout.duration / 60, "title": workoutName(workout.workoutActivityType)]) { _, new in new }
            return row
        }
        return ["calculationTime": formatter.string(from: morning), "retrievedAt": formatter.string(from: now),
                "timezone": calendar.timeZone.identifier, "hrvSamples": hrv, "restingSamples": rhr,
                "sleepSamples": sleep, "workouts": workouts, "readErrors": errors]
    }

    func readings(in section: String) -> [HealthReading] {
        readings.filter { $0.section == section }
    }

    private func readAll() async {
        let now = Date()
        var result: [HealthReading] = []
        await readHeartRateHistory(end: now)
        let pulse = heartRateHistory.first
        result.append(HealthReading(id: "heart-rate", section: "Hjärta och återhämtning", title: "Senaste puls", icon: "heart.fill", value: pulse.map { integer($0.beatsPerMinute) } ?? "—", unit: "slag/min", detail: pulse.map { "\($0.source) · \($0.date.formatted(date: .abbreviated, time: .shortened)) · Visa historik" } ?? "Ingen läsbar mätning · Visa historik"))
        await readRestingHeartRateHistory(end: now)
        let restingPulse = restingHeartRateHistory.first
        result.append(HealthReading(id: "resting-heart-rate", section: "Hjärta och återhämtning", title: "Vilopuls", icon: "heart.text.square.fill", value: restingPulse.map { integer($0.beatsPerMinute) } ?? "—", unit: "slag/min", detail: restingPulse.map { "\($0.source) · \($0.date.formatted(date: .abbreviated, time: .shortened)) · Visa historik" } ?? "Ingen läsbar mätning · Visa historik"))
        var spirometrySamples: [String: [HKQuantitySample]] = [:]
        for metric in latestMetrics where metric.id != "heart-rate" && metric.id != "resting-heart-rate" {
            let samples = await readMetricHistory(metric, end: now)
            if metric.id == "fev1" || metric.id == "fvc" { spirometrySamples[metric.id] = samples }
            let entry = metricHistory[metric.id]?.first
            result.append(HealthReading(id: metric.id, section: metric.section, title: metric.title, icon: metric.icon, value: entry?.value ?? "—", unit: metric.unitLabel, detail: entry.map { "\($0.detail) · \($0.date.formatted(date: .abbreviated, time: .shortened)) · Visa historik" } ?? "Ingen läsbar mätning · Visa historik"))
        }
        readSpirometryRatio(fev1: spirometrySamples["fev1", default: []], fvc: spirometrySamples["fvc", default: []])
        let ratio = metricHistory["fev1-fvc"]?.first
        result.append(HealthReading(id: "fev1-fvc", section: "Lungfunktion", title: "FEV₁/FVC", icon: "lungs.fill", value: ratio?.value ?? "—", unit: "%", detail: ratio.map { "\($0.detail) · \($0.date.formatted(date: .abbreviated, time: .shortened)) · Visa historik" } ?? "Kräver matchande FEV₁ och FVC · Visa historik"))
        await readStepHistory(end: now)
        let today = stepHistory.first { Calendar.current.isDate($0.date, inSameDayAs: now) }
        result.append(HealthReading(id: "steps", section: "Aktivitet idag", title: "Steg", icon: "figure.walk", value: today.map { integer($0.count) } ?? "—", unit: "steg", detail: today == nil ? "Ingen läsbar mätning idag · Visa historik" : "Idag · Visa hela steghistoriken"))
        for metric in dailyMetrics where metric.id != "steps" {
            await readDailyHistory(metric, end: now)
            let today = metricHistory[metric.id]?.first { Calendar.current.isDate($0.date, inSameDayAs: now) }
            result.append(HealthReading(id: metric.id, section: "Aktivitet idag", title: metric.title, icon: metric.icon, value: today?.value ?? "—", unit: metric.unitLabel, detail: today == nil ? "Ingen läsbar mätning idag · Visa historik" : "Idag · Visa hela historiken"))
        }
        await readSleepHistory(end: now)
        if let sleep = await sleep(end: now) {
            result.append(HealthReading(id: sleep.id, section: sleep.section, title: sleep.title, icon: sleep.icon, value: sleep.value, unit: sleep.unit, detail: "\(sleep.detail) · Visa historik"))
        } else {
            result.append(HealthReading(id: "sleep", section: "Sömn", title: "Registrerad sömn", icon: "moon.fill", value: "—", unit: "timmar", detail: "Ingen aktuell läsbar sömn · Visa historik"))
        }

        readings = result
        workouts = await recentWorkouts(end: now)
        let available = result.filter { $0.value != "—" }.count + workouts.count
        message = available == 0
            ? "Inga läsbara mätningar hittades. Kontrollera åtkomsten i Apple Hälsa och synkronisera Garmin Connect."
            : "\(available) mätvärden hittades i Apple Hälsa. Tryck på ett mätvärde för att se hela historiken."
    }

    private func readHeartRateHistory(end: Date) async {
        heartRateHistoryError = nil
        do {
            heartRateHistory = try await readPulseHistory(type: HKQuantityType(.heartRate), end: end)
        } catch {
            heartRateHistory = []
            heartRateHistoryError = "Pulshistoriken kunde inte läsas: \(error.localizedDescription)"
        }
    }

    private func readRestingHeartRateHistory(end: Date) async {
        restingHeartRateHistoryError = nil
        do {
            restingHeartRateHistory = try await readPulseHistory(type: HKQuantityType(.restingHeartRate), end: end)
        } catch {
            restingHeartRateHistory = []
            restingHeartRateHistoryError = "Vilopulshistoriken kunde inte läsas: \(error.localizedDescription)"
        }
    }

    private func readPulseHistory(type: HKQuantityType, end: Date) async throws -> [HeartRateReading] {
        try await withCheckedThrowingContinuation { continuation in
                let query = HKSampleQuery(
                    sampleType: type,
                    predicate: HKQuery.predicateForSamples(withStart: nil, end: end),
                    limit: HKObjectQueryNoLimit,
                    sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
                ) { _, samples, error in
                    if let error {
                        if self.isNoData(error) { continuation.resume(returning: [] as [HeartRateReading]) }
                        else { continuation.resume(throwing: error) }
                        return
                    }
                    let unit = HKUnit.count().unitDivided(by: .minute())
                    let readings = (samples ?? []).compactMap { sample -> HeartRateReading? in
                        guard let sample = sample as? HKQuantitySample else { return nil }
                        return HeartRateReading(id: sample.uuid, date: sample.endDate,
                                                beatsPerMinute: sample.quantity.doubleValue(for: unit),
                                                source: sample.sourceRevision.source.name)
                    }
                    continuation.resume(returning: readings)
                }
                store.execute(query)
            }
    }

    private func readStepHistory(end: Date) async {
        stepHistoryError = nil
        do {
            stepHistory = try await stepDays(end: end, calendar: .current)
        } catch {
            stepHistory = []
            stepHistoryError = "Steghistoriken kunde inte läsas: \(error.localizedDescription)"
        }
    }

    func portalStepHistory(start: Date? = nil, end: Date, calendar: Calendar) async throws -> [StepDay] {
        try await stepDays(start: start, end: end, calendar: calendar)
    }

    /// Apple Hälsa's daily totals, with Garmin's steps first on the days a Garmin watch was used.
    private func stepDays(start: Date? = nil, end: Date, calendar: Calendar) async throws -> [StepDay] {
        let steps = HKQuantityType(.stepCount)
        let days = try await dailyHistory(type: steps, unit: .count(), start: start, end: end, calendar: calendar)
        let garmin = try await garminSources(steps)
        guard !garmin.isEmpty, let first = try await firstSampleDate(type: steps, sources: garmin) else { return days }
        let start = max(start ?? .distantPast, calendar.startOfDay(for: first))
        guard start < end else { return days }
        let fromGarmin = HKQuery.predicateForObjects(from: garmin)
        let watch = try await quarters(type: steps, predicate: fromGarmin, unit: .count(), options: .cumulativeSum, start: start, end: end)
        let others = try await quarters(type: steps, predicate: NSCompoundPredicate(notPredicateWithSubpredicate: fromGarmin),
                                        unit: .count(), options: .cumulativeSum, start: start, end: end)
        // The pulse shows when the watch is worn without steps. It is empty if GoHealth may not read it.
        let heartRate = HKQuantityType(.heartRate), pulseSources = try await garminSources(heartRate)
        let pulse = pulseSources.isEmpty ? [:] : try await quarters(
            type: heartRate, predicate: HKQuery.predicateForObjects(from: pulseSources),
            unit: .count().unitDivided(by: .minute()), options: .discreteAverage, start: start, end: end)
        let totals = GarminSteps.totals(garmin: watch, others: others, garminPulse: Set(pulse.keys), calendar: calendar)
        return days.map { StepDay(date: $0.date, count: totals[$0.date] ?? $0.count) }
    }

    private func garminSources(_ type: HKSampleType) async throws -> Set<HKSource> {
        try await withCheckedThrowingContinuation { continuation in
            store.execute(HKSourceQuery(sampleType: type, samplePredicate: nil) { _, sources, error in
                if let error, !self.isNoData(error) { continuation.resume(throwing: error) }
                else { continuation.resume(returning: (sources ?? []).filter { $0.bundleIdentifier.hasPrefix("com.garmin.connect") }) }
            })
        }
    }

    private func firstSampleDate(type: HKSampleType, sources: Set<HKSource>) async throws -> Date? {
        try await withCheckedThrowingContinuation { continuation in
            store.execute(HKSampleQuery(sampleType: type, predicate: HKQuery.predicateForObjects(from: sources), limit: 1,
                                        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, samples, error in
                if let error, !self.isNoData(error) { continuation.resume(throwing: error) }
                else { continuation.resume(returning: samples?.first?.startDate) }
            })
        }
    }

    /// One value per quarter of an hour that has data.
    private func quarters(type: HKQuantityType, predicate: NSPredicate, unit: HKUnit, options: HKStatisticsOptions,
                          start: Date, end: Date) async throws -> [Date: Double] {
        let period = HKQuery.predicateForSamples(withStart: start, end: end)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: type, quantitySamplePredicate: NSCompoundPredicate(andPredicateWithSubpredicates: [predicate, period]),
                options: options, anchorDate: start, intervalComponents: DateComponents(second: Int(GarminSteps.slot)))
            query.initialResultsHandler = { _, collection, error in
                if let error, !self.isNoData(error) { continuation.resume(throwing: error); return }
                var values: [Date: Double] = [:]
                for part in collection?.statistics() ?? [] where part.startDate >= start {
                    if let quantity = part.sumQuantity() ?? part.averageQuantity() { values[part.startDate] = quantity.doubleValue(for: unit) }
                }
                continuation.resume(returning: values)
            }
            store.execute(query)
        }
    }

    private func dailyHistory(type: HKQuantityType, unit: HKUnit, start: Date? = nil, end: Date, calendar: Calendar = .current) async throws -> [StepDay] {
        try await withCheckedThrowingContinuation { continuation in
                let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
                let first = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, samples, error in
                    if let error {
                        if self.isNoData(error) { continuation.resume(returning: [] as [StepDay]) }
                        else { continuation.resume(throwing: error) }
                        return
                    }
                    guard let earliest = samples?.first else {
                        continuation.resume(returning: [] as [StepDay])
                        return
                    }
                    let firstDay = max(start ?? .distantPast, calendar.startOfDay(for: earliest.startDate))
                    let interval = DateComponents(calendar: calendar, timeZone: calendar.timeZone, day: 1)
                    let query = HKStatisticsCollectionQuery(quantityType: type,
                        quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: end),
                        options: .cumulativeSum, anchorDate: calendar.startOfDay(for: end), intervalComponents: interval)
                    query.initialResultsHandler = { _, collection, error in
                        if let error { continuation.resume(throwing: error); return }
                        var days: [StepDay] = []
                        collection?.enumerateStatistics(from: firstDay, to: end) { statistics, _ in
                            if let sum = statistics.sumQuantity() {
                                days.append(StepDay(date: statistics.startDate, count: sum.doubleValue(for: unit)))
                            }
                        }
                        continuation.resume(returning: days.sorted { $0.date > $1.date })
                    }
                    self.store.execute(query)
                }
                store.execute(first)
            }
    }

    private func allSamples(type: HKSampleType, end: Date) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: HKQuery.predicateForSamples(withStart: nil, end: end), limit: HKObjectQueryNoLimit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, error in
                if let error, !self.isNoData(error) { continuation.resume(throwing: error) }
                else { continuation.resume(returning: samples ?? []) }
            }
            store.execute(query)
        }
    }

    private func readMetricHistory(_ metric: LatestMetric, end: Date) async -> [HKQuantitySample] {
        metricHistoryErrors[metric.id] = nil
        do {
            let samples = try await allSamples(type: metric.type, end: end).compactMap { $0 as? HKQuantitySample }
            metricHistory[metric.id] = samples.map { sample in
                let value = sample.quantity.doubleValue(for: metric.unit)
                return MetricHistoryEntry(id: sample.uuid.uuidString, date: sample.endDate, value: metric.transform(value), detail: sample.sourceRevision.source.name, numericValue: value)
            }
            return samples
        } catch {
            metricHistory[metric.id] = []
            metricHistoryErrors[metric.id] = "Historiken kunde inte läsas: \(error.localizedDescription)"
            return []
        }
    }

    func portalSpirometryHistory() async throws -> [MetricHistoryEntry] {
        let end = Date()
        let fev1 = try await allSamples(type: HKQuantityType(.forcedExpiratoryVolume1), end: end)
        let fvc = try await allSamples(type: HKQuantityType(.forcedVitalCapacity), end: end)
        return spirometryRatio(fev1: fev1.compactMap { $0 as? HKQuantitySample }, fvc: fvc.compactMap { $0 as? HKQuantitySample })
    }

    private func readSpirometryRatio(fev1: [HKQuantitySample], fvc: [HKQuantitySample]) {
        metricHistory["fev1-fvc"] = spirometryRatio(fev1: fev1, fvc: fvc)
    }

    private func spirometryRatio(fev1: [HKQuantitySample], fvc: [HKQuantitySample]) -> [MetricHistoryEntry] {
        func measurement(_ sample: HKQuantitySample) -> SpirometrySample {
            let revision = sample.sourceRevision
            let os = revision.operatingSystemVersion
            let device = sample.device
            return SpirometrySample(
                id: sample.uuid.uuidString,
                measurement: .init(start: sample.startDate, end: sample.endDate,
                                   source: [revision.source.bundleIdentifier, revision.version, revision.productType,
                                            "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"],
                                   device: [device?.name, device?.manufacturer, device?.model, device?.hardwareVersion,
                                            device?.firmwareVersion, device?.softwareVersion, device?.localIdentifier,
                                            device?.udiDeviceIdentifier]),
                sourceName: revision.source.name, liters: sample.quantity.doubleValue(for: .liter()))
        }
        metricHistoryErrors["fev1-fvc"] = metricHistoryErrors["fev1"] ?? metricHistoryErrors["fvc"]
        return SpirometryRatio.history(fev1: fev1.map(measurement), fvc: fvc.map(measurement)).map {
            MetricHistoryEntry(id: $0.id, date: $0.date, value: oneDecimal($0.percent),
                               detail: "\($0.sourceName) · Beräknad FEV₁/FVC", numericValue: $0.percent)
        }
    }

    private func readDailyHistory(_ metric: DailyMetric, end: Date) async {
        metricHistoryErrors[metric.id] = nil
        do {
            metricHistory[metric.id] = try await dailyHistory(type: metric.type, unit: metric.unit, end: end).map {
                MetricHistoryEntry(id: String($0.date.timeIntervalSince1970), date: $0.date, value: metric.transform($0.count), detail: "Dagssumma · Apple Hälsa",
                                   numericValue: $0.count)
            }
        } catch {
            metricHistory[metric.id] = []
            metricHistoryErrors[metric.id] = "Historiken kunde inte läsas: \(error.localizedDescription)"
        }
    }

    private func readSleepHistory(end: Date) async {
        metricHistoryErrors["sleep"] = nil
        do {
            let samples = try await allSamples(type: sleepType, end: end).compactMap { $0 as? HKCategorySample }
            let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue]
            let calendar = Calendar.current
            // One entry per night, kept on the morning it ends, the same nights as the care team sees in the portal.
            var intervals: [DateInterval] = []
            var sourcesByNight: [Date: Set<String>] = [:]
            for sample in samples where asleep.contains(sample.value) {
                let finish = min(sample.endDate, end)
                guard finish > sample.startDate else { continue }
                intervals.append(DateInterval(start: sample.startDate, end: finish))
                sourcesByNight[SleepNights.wakeDay(forEnd: finish, calendar: calendar), default: []].insert(sample.sourceRevision.source.name)
            }
            metricHistory["sleep"] = SleepNights.totals(intervals, now: end, calendar: calendar).map { night, seconds in
                let hours = seconds / 3600
                return MetricHistoryEntry(id: String(night.timeIntervalSince1970), date: night, value: oneDecimal(hours), detail: sourcesByNight[night, default: []].sorted().joined(separator: ", "),
                                          numericValue: hours)
            }.sorted { $0.date > $1.date }
            // The stages behind them, for the sleep view: one source per night, kept on this iPhone.
            sleepNights = SleepNights.nights(samples.map {
                SleepSample(start: $0.startDate, end: $0.endDate, value: $0.value, source: $0.sourceRevision.source.name)
            }, now: end, calendar: calendar)
        } catch {
            metricHistory["sleep"] = []
            sleepNights = []
            metricHistoryErrors["sleep"] = "Historiken kunde inte läsas: \(error.localizedDescription)"
        }
    }

    /// The newest completed or ongoing night, not a sum of the last 36 hours, which could hold parts of two nights.
    private func sleep(end: Date) async -> HealthReading? {
        let start = end.addingTimeInterval(-36 * 60 * 60)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let samples = await samples(type: sleepType, predicate: predicate).compactMap { $0 as? HKCategorySample }
        let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue]
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: end)
        let periods = samples.filter { asleep.contains($0.value) && min($0.endDate, end) > $0.startDate }
            .map { (interval: DateInterval(start: $0.startDate, end: min($0.endDate, end)), source: $0.sourceRevision.source.name) }
        let nights = SleepNights.totals(periods.map(\.interval), now: end, calendar: calendar)
        // An afternoon nap belongs to the coming night, which is not over yet.
        guard let night = nights.keys.filter({ $0 <= today }).max(), let seconds = nights[night] else { return nil }
        let sources = Set(periods.filter { SleepNights.wakeDay(forEnd: $0.interval.end, calendar: calendar) == night }.map(\.source))
            .sorted().joined(separator: ", ")
        return HealthReading(id: "sleep", section: "Sömn", title: "Registrerad sömn", icon: "moon.fill", value: oneDecimal(seconds / 3600), unit: "timmar",
                             detail: "\(sources) · natten \(SleepNights.shortName(wakeDay: night, calendar: calendar))")
    }

    private func recentWorkouts(end: Date) async -> [WorkoutReading] {
        // A year: the personal bests on Träning, and the months in Aktivitet with the ones before to compare with.
        let start = Calendar.current.date(byAdding: .day, value: -366, to: end)!
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        return await samples(type: workoutType, predicate: predicate, limit: 1000).compactMap { sample in
            guard let workout = sample as? HKWorkout else { return nil }
            let distance = [HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling), HKQuantityType(.distanceSwimming)]
                .lazy.compactMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)) }
                .first
            return WorkoutReading(id: workout.uuid, title: workoutName(workout.workoutActivityType), detail: "\((workout.duration / 60).formatted(.number.precision(.fractionLength(0)))) min · \(workout.sourceRevision.source.name) · \(workout.startDate.formatted(date: .abbreviated, time: .shortened))",
                                  start: workout.startDate, minutes: workout.duration / 60,
                                  kilometers: distance.flatMap { $0 > 0 ? $0 : nil },
                                  symbol: workoutSymbol(workout.workoutActivityType))
        }
    }

    private func workoutSymbol(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .walking: "figure.walk"
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "figure.strengthtraining.traditional"
        case .hiking: "figure.hiking"
        default: "figure.mixed.cardio"
        }
    }

    private func samples(type: HKSampleType, predicate: NSPredicate, limit: Int = HKObjectQueryNoLimit) async -> [HKSample] {
        await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, error in
                if let error, !self.isNoData(error) { print("HealthKit query failed: \(error)") }
                continuation.resume(returning: samples ?? [])
            }
            store.execute(query)
        }
    }

    private nonisolated func isNoData(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == HKErrorDomain && error.code == HKError.Code.errorNoData.rawValue
    }

    private func workoutName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .walking: "Promenad"
        case .running: "Löpning"
        case .cycling: "Cykling"
        case .swimming: "Simning"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Styrketräning"
        case .hiking: "Vandring"
        default: "Träningspass"
        }
    }

    private func integer(_ value: Double) -> String { Int(value.rounded()).formatted() }
    private func oneDecimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
    private func twoDecimals(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }
}
