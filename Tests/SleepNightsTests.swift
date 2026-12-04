import Foundation

// Run with swiftc GoHealth/SleepNights.swift Tests/SleepNightsTests.swift -o /tmp/sleep-nights-tests
@main
enum SleepNightsTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
        }
        func day(_ day: Int, month: Int = 12) -> Date { at(day, 0, month: month) }
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }

        // The night is stored on the morning it ends, the same rule as the portal and the database.
        check(SleepNights.wakeDay(forEnd: at(4, 8, 32), calendar: calendar) == day(4), "a night ending Friday morning is Friday's")
        check(SleepNights.wakeDay(forEnd: at(4, 11, 59), calendar: calendar) == day(4), "sleep ending before noon is the night before")
        check(SleepNights.wakeDay(forEnd: at(4, 15), calendar: calendar) == day(5), "an afternoon nap counts to the coming night")
        check(SleepNights.wakeDay(forEnd: at(3, 23, 50), calendar: calendar) == day(4), "sleep ending before midnight is the same night")

        // Before, sleep over midnight was split between two calendar days. Now one night, overlaps once.
        let nights = SleepNights.totals([
            DateInterval(start: at(3, 23, 10), end: at(4, 3)),     // core, across midnight
            DateInterval(start: at(4, 2), end: at(4, 3, 30)),      // a second source overlapping it
            DateInterval(start: at(4, 4), end: at(4, 7, 10)),
            DateInterval(start: at(2, 23, 30), end: at(3, 6, 30)), // the night before
            DateInterval(start: at(4, 14), end: at(4, 14, 30)),    // nap
            DateInterval(start: at(4, 23), end: at(5, 7)),         // not over yet
        ], now: at(4, 23, 30), calendar: calendar)
        check(nights[day(4)] == (4 * 60 + 20 + 3 * 60 + 10) * 60, "one night, overlap counted once: \(nights[day(4)] ?? -1)")
        check(nights[day(3)] == 7 * 3600, "the night before stays its own")
        check(nights[day(5)] == 60 * 60, "the coming night has the nap and the first half hour so far, nothing after now")
        check(nights.count == 3, "three nights")

        check(SleepNights.name(wakeDay: day(4), calendar: calendar) == "tors 3–fre 4 dec", SleepNights.name(wakeDay: day(4), calendar: calendar))
        check(SleepNights.name(wakeDay: day(1), calendar: calendar) == "mån 30 nov–tis 1 dec", SleepNights.name(wakeDay: day(1), calendar: calendar))
        check(SleepNights.shortName(wakeDay: day(4), calendar: calendar) == "tors–fre", SleepNights.shortName(wakeDay: day(4), calendar: calendar))
        check(SleepNights.spokenName(wakeDay: day(4), calendar: calendar) == "Natten mellan torsdag 3 och fredag 4 december",
              SleepNights.spokenName(wakeDay: day(4), calendar: calendar))
        print("SleepNights: all checks passed")
    }
}
