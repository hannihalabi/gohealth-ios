import Foundation

/// The sleep over several nights, for a month in the calendar and in the year's wheel: the mean of the nights' scores
/// and of each goal. Only nights with sleep stages have a score and count.
struct SleepMean: Equatable {
    /// From here a night, a month or a year is green, as for activity.
    static let green = 70

    /// 0 to 100.
    let total: Double
    /// Each goal's share, 0 to 1.
    let shares: [SleepGoal: Double]
    let seconds: [SleepGoal: TimeInterval]
    let nights: Int
    /// The nights in green.
    let green: Int

    init?(_ scores: [SleepScore]) {
        guard !scores.isEmpty else { return nil }
        let count = Double(scores.count)
        total = scores.reduce(0) { $0 + Double($1.total) } / count
        nights = scores.count
        green = scores.filter { $0.total >= Self.green }.count
        var shares: [SleepGoal: Double] = [:], seconds: [SleepGoal: TimeInterval] = [:]
        for factor in scores.flatMap(\.factors) {
            shares[factor.goal, default: 0] += factor.share / count
            seconds[factor.goal, default: 0] += factor.seconds / count
        }
        self.shares = shares
        self.seconds = seconds
    }
}

/// A calendar year of sleep month by month. A night counts to the morning it ends, so the night to 1 January is the new
/// year's first.
struct SleepYear: Equatable {
    struct Month: Identifiable, Equatable {
        /// 1 for January to 12.
        let number: Int
        let start: Date
        /// nil without a scored night, as for the months to come.
        let mean: SleepMean?
        var id: Int { number }
    }

    let year: Int
    let months: [Month]
    let mean: SleepMean?

    /// `scores` by the night's wake day.
    init(_ year: Int, scores: [Date: SleepScore], calendar: Calendar) {
        let own = scores.filter { calendar.component(.year, from: $0.key) == year }
        let byMonth = Dictionary(grouping: own) { calendar.component(.month, from: $0.key) }
        self.year = year
        months = (1...12).compactMap { number in
            calendar.date(from: DateComponents(year: year, month: number, day: 1)).map { start in
                Month(number: number, start: start, mean: SleepMean((byMonth[number] ?? []).map(\.value)))
            }
        }
        mean = SleepMean(own.map(\.value))
    }
}
