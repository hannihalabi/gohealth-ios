import Foundation

// Run with swiftc -parse-as-library GoHealth/Nutrition.swift GoHealth/NutritionSamples.swift GoHealth/Glucose.swift GoHealth/GlucoseSamples.swift GoHealth/Supplement.swift Tests/GlucoseTests.swift -o /tmp/glucose-tests

@main
enum GlucoseTests {
    static var failures = 0

    static func check(_ condition: Bool, _ label: String) {
        if !condition { failures += 1; print("FAILED: \(label)") }
    }

    static func near(_ value: Double, _ expected: Double, _ tolerance: Double = 0.01) -> Bool {
        abs(value - expected) <= tolerance
    }

    @MainActor
    static func main() throws {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 0))!
        func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

        // Ranges at their edges.
        check(GlucoseBand.of(2.9) == .veryLow && GlucoseBand.of(3.0) == .low && GlucoseBand.of(3.9) == .inRange,
              "low edges")
        check(GlucoseBand.of(10.0) == .inRange && GlucoseBand.of(10.1) == .high && GlucoseBand.of(14.0) == .veryHigh,
              "high edges")

        // A flat line at 6.0 every five minutes for a day: all in range, no variation, a GMI of about 40.9 mmol/mol.
        let flat = (0..<288).map { GlucoseReading(date: at(Double($0) * 5), mmol: 6.0) }
        let day = DateInterval(start: start, duration: 86_400)
        let flatStats = GlucoseStats.make(flat, interval: day, sampling: 300)!
        check(near(flatStats.mean, 6.0) && near(flatStats.sd, 0) && near(flatStats.inRange, 1), "flat day in range")
        check(near(flatStats.coverage, 1), "a full day of readings covers the day")
        check(near(flatStats.gmiMmolMol, 40.95, 0.05) && near(flatStats.gmiPercent, 5.896, 0.01), "GMI")
        check(flatStats.gri == 0 && flatStats.griZone == "A", "no risk on a flat day")
        check(near(flatStats.tightShare, 1), "6.0 is in the tight range")

        // 80 of 288 readings at 12 (high) and the rest at 5: in range 72.2 percent, high 27.8, GRI 0.8 × 27.8 = 22.2.
        let mixed = (0..<288).map { GlucoseReading(date: at(Double($0) * 5), mmol: $0 < 80 ? 12 : 5) }
        let mixedStats = GlucoseStats.make(mixed, interval: day, sampling: 300)!
        check(near(mixedStats.inRange, 208.0 / 288) && near(mixedStats.shares[.high] ?? 0, 80.0 / 288), "shares by time")
        check(near(mixedStats.gri, 22.22) && mixedStats.griZone == "B", "GRI of a quarter high")
        check(!GlucoseBand.high.meetsTarget(mixedStats.shares) && GlucoseBand.inRange.meetsTarget(mixedStats.shares),
              "targets")

        // Shares weigh readings by time: a sensor every minute counts the same as one every five.
        let everyMinute = (0..<(24 * 60)).map { GlucoseReading(date: at(Double($0)), mmol: $0 < 360 ? 12 : 5) }
        let minuteStats = GlucoseStats.make(everyMinute, interval: day, sampling: 60)!
        check(near(minuteStats.inRange, 0.75), "time weighting does not depend on the sensor's rate")

        // Half a day without readings halves the coverage and is not counted as any range.
        let halfDay = flat.filter { $0.date < at(720) }
        let halfStats = GlucoseStats.make(halfDay, interval: day, sampling: 300)!
        check(near(halfStats.coverage, 0.5, 0.01) && !halfStats.isSufficient, "coverage")

        // A low period of 30 minutes and a high one of 10 minutes: only the low counts as an event.
        var withEvents = flat
        withEvents = withEvents.map { reading in
            let minute = reading.date.timeIntervalSince(start) / 60
            if minute >= 180 && minute < 210 { return GlucoseReading(date: reading.date, mmol: 3.4) }
            if minute >= 600 && minute < 610 { return GlucoseReading(date: reading.date, mmol: 11) }
            return reading
        }
        let log = GlucoseLog(readings: withEvents, calendar: calendar)
        let events = log.events(in: day)
        check(events.count == 1 && events.first?.kind == .low && near(events.first?.extreme ?? 0, 3.4), "events")
        check(near(events.first?.minutes ?? 0, 30), "the low period lasts thirty minutes")

        // A meal at noon: from 5.0 up to 8.0 at 45 minutes and back by 2 hours.
        let curve = (0..<288).map { index -> GlucoseReading in
            let minute = Double(index) * 5
            let after = minute - 720
            let value = after < 0 || after > 120 ? 5.0 : after <= 45 ? 5 + 3 * after / 45 : 8 - 3 * (after - 45) / 75
            return GlucoseReading(date: at(minute), mmol: value)
        }
        let mealLog = GlucoseLog(readings: curve, calendar: calendar)
        let response = mealLog.response(to: at(720))!
        check(near(response.baseline, 5) && near(response.peak, 8) && near(response.rise, 3), "meal response peak")
        check(near(response.minutesToPeak, 45) && response.size == .large && response.spiked, "meal response timing")
        check(near(response.minutesBack ?? 0, 115, 5.1), "back to the level before")
        // Triangle of 3 mmol/L over 2 hours: 3 × 2 / 2 = 3.
        check(near(response.area, 3, 0.05), "area above the level before")
        check(mealLog.response(to: at(1430)) == nil, "no answer without readings after the meal")

        // Trend from the last quarter of an hour.
        let rising = (0..<6).map { GlucoseReading(date: at(Double($0) * 3), mmol: 5 + Double($0) * 0.24) }
        check(GlucoseLog(readings: rising).trend(now: at(16)) == .rising, "rising at 0.08 per minute")
        let fast = (0..<6).map { GlucoseReading(date: at(Double($0) * 3), mmol: 5 + Double($0) * 0.4) }
        check(GlucoseLog(readings: fast).trend(now: at(16)) == .risingFast, "rising fast at 0.13 per minute")
        let steady = (0..<6).map { GlucoseReading(date: at(Double($0) * 3), mmol: 5.5) }
        check(GlucoseLog(readings: steady).trend(now: at(16)) == .steady, "steady")
        check(GlucoseLog(readings: steady).trend(now: at(60)) == nil, "no trend from an old reading")

        // MAGE: a swing of 4 up and down, again and again, is 4.
        let swings = (0..<200).map { GlucoseReading(date: at(Double($0) * 5), mmol: $0 / 10 % 2 == 0 ? 5 : 9) }
        let swingStats = GlucoseStats.make(swings, interval: DateInterval(start: start, duration: 1000 * 60), sampling: 300)!
        check(near(swingStats.mage ?? 0, 4, 0.01), "MAGE")

        // The profile has the percentiles in order.
        let profile = log.profile(in: day)
        check(!profile.isEmpty && profile.allSatisfy { $0.p5 <= $0.p25 && $0.p25 <= $0.p50 && $0.p50 <= $0.p75 && $0.p75 <= $0.p95 },
              "AGP percentiles in order")

        // The targets: a flat day meets them all; a quarter high misses the time above range.
        let flatTargets = GlucoseTarget.make(flatStats)
        check(flatTargets.count == 7 && flatTargets.allSatisfy(\.met), "a flat day meets every target")
        check(flatTargets.allSatisfy { $0.ratio <= GlucoseTarget.ceiling }, "ratios are capped")
        let mixedTargets = GlucoseTarget.make(mixedStats)
        check(mixedTargets.first { $0.id == "above" }?.met == false, "a quarter high misses the time above range")
        check(mixedTargets.first { $0.id == "inRange" }?.met == true, "72 percent in range meets the target")
        check(GlucoseTarget.make(halfStats).first { $0.id == "coverage" }?.met == false, "half a day of data misses it")

        // The score: perfect on a flat day, lower with highs.
        check(GlucoseScore.make(flatStats)?.total == 100, "a flat day scores 100")
        check((GlucoseScore.make(mixedStats)?.total ?? 100) < 70, "a quarter high scores lower")

        // The test profile's sensor follows its meals.
        var stockholm = Calendar(identifier: .gregorian)
        stockholm.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let now = stockholm.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 13, minute: 27))!
        let meals = NutritionSamples.meals(now: now, calendar: stockholm)
        let samples = GlucoseSamples.readings(now: now, meals: meals, calendar: stockholm)
        let sampleLog = GlucoseLog(readings: samples, calendar: stockholm)
        let fortnight = sampleLog.stats(in: sampleLog.lastDays(14, now: now))!
        print(String(format: "Test sensor: %d readings, mean %.2f, SD %.2f, CV %.1f%%, TIR %.1f%%, TITR %.1f%%, low %.1f%%, high %.1f%%, GRI %.1f, GMI %.1f, MAGE %.2f, coverage %.1f%%",
                     fortnight.count, fortnight.mean, fortnight.sd, fortnight.cv, fortnight.inRange * 100,
                     fortnight.tightShare * 100, fortnight.belowRange * 100, fortnight.aboveRange * 100, fortnight.gri,
                     fortnight.gmiMmolMol, fortnight.mage ?? 0, fortnight.coverage * 100))
        check(fortnight.mean > 5 && fortnight.mean < 6.6, "the test sensor's mean is that of a person without diabetes")
        check(fortnight.coverage > 0.95 && fortnight.coverage < 1, "the sensor change shows as a short gap")
        let sampleEvents = sampleLog.events(in: sampleLog.lastDays(14, now: now))
        check(sampleEvents.contains { $0.isLow }, "the test sensor has the night low")
        let responses = sampleLog.responses(to: meals)
        check(responses.count >= 40, "most test meals have an answer (\(responses.count))")
        let sizes = Dictionary(grouping: responses, by: { $0.response.size }).mapValues(\.count)
        print("Meal answers: small \(sizes[.small] ?? 0), moderate \(sizes[.moderate] ?? 0), large \(sizes[.large] ?? 0)")
        for (meal, response) in responses.prefix(8) {
            print(String(format: "  %@ %@: +%.1f to %.1f at %.0f min, back %@, area %.2f", meal.date.formatted(date: .abbreviated, time: .shortened),
                         meal.title, response.rise, response.peak, response.minutesToPeak,
                         response.minutesBack.map { String(format: "%.0f", $0) } ?? "–", response.area))
        }
        check(sizes[.large] ?? 0 > 0 && sizes[.small] ?? 0 > 0, "the test meals answer differently")
        if let snapshot = GlucoseGradeSnapshot.make(sampleLog, now: now) {
            print("Glucose score \(snapshot.score), TIR \(Int(snapshot.timeInRange * 100)) %, trend \(snapshot.trend.map { Int($0) })")
        } else {
            check(false, "the test sensor gives a glucose score")
        }

        // DH4: the tablet adds to the food, and the upper levels are checked.
        let dh4 = SupplementProduct.dh4
        check(dh4.nutrients.contains(.vitaminD) && !dh4.nutrients.contains(.iron), "DH4's nutrients")
        check(dh4.overUpperLevel(food: .zero).isEmpty, "DH4 alone stays under every upper level")
        check(dh4.overUpperLevel(food: NutrientAmounts([.vitaminD: 90])) == [.vitaminD], "food and tablet past the level")
        check(dh4.overUpperLevel(food: NutrientAmounts([.magnesium: 600])).isEmpty, "magnesium counts the tablet only")

        let supplements = SupplementStore(accountID: UUID(), isBeta: true, now: now, calendar: stockholm)
        check(supplements.answer(on: now) == nil, "the test profile has not answered today")
        check(supplements.taken(on: stockholm.date(byAdding: .day, value: -1, to: now)!), "taken yesterday")
        check(!supplements.taken(on: stockholm.date(byAdding: .day, value: -3, to: now)!), "missed three days ago")
        supplements.record(true, now: now)
        check(supplements.taken(on: now), "answered yes today")
        supplements.record(nil, now: now)
        check(supplements.answer(on: now) == nil, "undone")
        check(supplements.lastDays(7, now: now).count == 7, "a week of answers")

        print(failures == 0 ? "All glucose tests passed" : "\(failures) failed")
        if failures > 0 { exit(1) }
    }
}
