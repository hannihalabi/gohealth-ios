import Foundation

/// A night of sleep belongs to the morning it ends: sleep that ends between 12:00 the day before and 12:00 that day.
/// It is the same rule as in the care team's portal, so the patient and the clinician see the same nights and hours.
/// A night is named by both days, "tors 3–fre 4 dec", never by one weekday, which can be read as the night after it.
enum SleepNights {
    /// Start of the day the night ends, for sleep ending at `end`. Sleep ending after noon counts to the next night.
    static func wakeDay(forEnd end: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: end)
        return calendar.component(.hour, from: end) < 12 ? day : calendar.date(byAdding: .day, value: 1, to: day) ?? day
    }

    /// Asleep time per night, keyed by its wake day. Overlapping stages and sources count once; nothing after `now`.
    static func totals(_ intervals: [DateInterval], now: Date, calendar: Calendar) -> [Date: TimeInterval] {
        var byNight: [Date: [DateInterval]] = [:]
        for interval in intervals {
            let end = min(interval.end, now)
            guard end > interval.start else { continue }
            byNight[wakeDay(forEnd: end, calendar: calendar), default: []].append(DateInterval(start: interval.start, end: end))
        }
        return byNight.mapValues(merged)
    }

    /// Total length of the intervals with overlaps counted once.
    static func merged(_ intervals: [DateInterval]) -> TimeInterval {
        var merged: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) where interval.duration > 0 {
            if let previous = merged.last, interval.start <= previous.end {
                merged[merged.count - 1] = DateInterval(start: previous.start, end: max(previous.end, interval.end))
            } else { merged.append(interval) }
        }
        return merged.reduce(0) { $0 + $1.duration }
    }

    /// "tors 3–fre 4 dec", or "mån 30 nov–tis 1 dec" across a month.
    static func name(wakeDay: Date, calendar: Calendar) -> String {
        let start = calendar.date(byAdding: .day, value: -1, to: wakeDay) ?? wakeDay
        let f = Format(calendar: calendar)
        return f.month(start) == f.month(wakeDay)
            ? "\(f.weekday(start)) \(f.day(start))–\(f.weekday(wakeDay)) \(f.day(wakeDay)) \(f.month(wakeDay))"
            : "\(f.weekday(start)) \(f.day(start)) \(f.month(start))–\(f.weekday(wakeDay)) \(f.day(wakeDay)) \(f.month(wakeDay))"
    }

    /// "tors–fre"
    static func shortName(wakeDay: Date, calendar: Calendar) -> String {
        let start = calendar.date(byAdding: .day, value: -1, to: wakeDay) ?? wakeDay
        let f = Format(calendar: calendar)
        return "\(f.weekday(start))–\(f.weekday(wakeDay))"
    }

    /// "Natten mellan torsdag 3 och fredag 4 december", for VoiceOver.
    static func spokenName(wakeDay: Date, calendar: Calendar) -> String {
        let start = calendar.date(byAdding: .day, value: -1, to: wakeDay) ?? wakeDay
        let f = Format(calendar: calendar)
        return "Natten mellan \(f.text(start, "EEEE d")) och \(f.text(wakeDay, "EEEE d MMMM"))"
    }

    /// Swedish names whatever the phone's language: the app and the portal are in Swedish.
    private struct Format {
        let calendar: Calendar
        func text(_ date: Date, _ pattern: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "sv_SE")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = pattern
            return formatter.string(from: date)
        }
        func weekday(_ date: Date) -> String { text(date, "EEE").replacingOccurrences(of: ".", with: "") }
        func day(_ date: Date) -> String { text(date, "d") }
        func month(_ date: Date) -> String { text(date, "MMM").replacingOccurrences(of: ".", with: "") }
    }
}
