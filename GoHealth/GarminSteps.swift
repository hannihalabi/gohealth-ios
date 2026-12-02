import Foundation

/// Apple Hälsa lets the iPhone's steps win whenever the phone and a Garmin watch counted at the same time, so a day with
/// the phone on the desk comes out far too low. Here the watch counts for as long as it is worn, and the other sources
/// only fill in while it is off. Values are keyed by the start of their quarter of an hour, Garmin's own resolution.
enum GarminSteps {
    static let slot: TimeInterval = 15 * 60
    /// Garmin saves nothing for a quarter without steps or pulse. A pause up to this long is still a worn watch.
    static let longestPause: TimeInterval = 60 * 60

    /// The day's total for every day Garmin counted steps. Other days are left to Apple Hälsa's own total.
    static func totals(garmin: [Date: Double], others: [Date: Double], garminPulse: Set<Date>, calendar: Calendar) -> [Date: Double] {
        var totals: [Date: Double] = [:]
        for (time, steps) in garmin where steps > 0 { totals[calendar.startOfDay(for: time), default: 0] += steps }
        let worn = wornSlots(garminPulse.union(garmin.filter { $0.value > 0 }.keys))
        for (time, steps) in others where !worn.contains(time) {
            let day = calendar.startOfDay(for: time)
            if totals[day] != nil { totals[day]! += steps }
        }
        return totals
    }

    private static func wornSlots(_ seen: Set<Date>) -> Set<Date> {
        var worn = seen
        let times = seen.sorted()
        for (time, next) in zip(times, times.dropFirst()) where next.timeIntervalSince(time) <= longestPause + slot {
            var between = time.addingTimeInterval(slot)
            while between < next {
                worn.insert(between)
                between.addTimeInterval(slot)
            }
        }
        return worn
    }
}
