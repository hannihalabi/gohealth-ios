import Foundation

// Run with swiftc GoHealth/GarminSteps.swift Tests/GarminStepsTests.swift -o /tmp/garmin-steps-tests
@main
enum GarminStepsTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let first = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
            calendar.date(byAdding: .day, value: day, to: first)!.addingTimeInterval(Double(hour * 60 + minute) * 60)
        }
        func total(_ garmin: [Date: Double], _ others: [Date: Double], pulse: Set<Date> = []) -> Double? {
            GarminSteps.totals(garmin: garmin, others: others, garminPulse: pulse, calendar: calendar)[first]
        }
        func pulse(from start: Int, to end: Int) -> Set<Date> {
            Set((start * 4..<end * 4).map { at(0, $0 * 15) })
        }

        // Worn all day: exactly Garmin's number, whether the phone counted more or less in the same quarter.
        precondition(total([at(9): 900, at(18): 600], [at(9): 100, at(12): 50, at(18): 700], pulse: pulse(from: 0, to: 24)) == 1500)
        // A short pause in the watch's data does not let the phone in; a longer one means the watch is off.
        precondition(total([at(9): 900, at(10, 15): 100], [at(9, 30): 63]) == 1000)
        precondition(total([at(9): 900, at(10, 30): 100], [at(9, 30): 63]) == 1063)
        // Taken off in the morning: the phone carries the rest of the day.
        precondition(total([at(8): 1120], [at(8): 800, at(13): 3000, at(20): 2000], pulse: pulse(from: 0, to: 10)) == 6120)
        // Before the watch was put on the phone counts too.
        precondition(total([at(10): 500], [at(1, 45): 75], pulse: pulse(from: 9, to: 24)) == 575)
        // Pulse but no steps: the watch was worn and still.
        precondition(total([at(8): 10], [at(15): 400], pulse: pulse(from: 8, to: 20)) == 10)
        // Days without Garmin steps are left to Apple Hälsa.
        precondition(total([:], [at(9): 4000]) == nil)
        precondition(total([at(9): 0], [at(9): 4000]) == nil)

        // Days are kept apart, also when the watch is worn over midnight.
        let days = GarminSteps.totals(garmin: [at(23, 45): 40, at(0, 0, day: 1): 60], others: [at(12, 0, day: 1): 5, at(12, 0, day: 2): 7],
                                      garminPulse: [], calendar: calendar)
        precondition(days == [first: 40, at(0, 0, day: 1): 65])
        print("Garmin step tests passed")
    }
}
