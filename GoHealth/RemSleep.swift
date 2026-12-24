import Foundation

/**
 REM over one or several nights, measured against what is known of good REM. There is no official least number of minutes:
 the National Sleep Foundation's panel counts 21–30 % of the night as good sleep for adults (Ohayon 2017) and says that
 more is not always better. With the seven hours adults are advised to sleep that is about one and a half to two hours.
 REM without interruptions is tied to calmer feelings the next day (Wassing 2019), and a night has four to five cycles,
 each with its period of REM, the longest towards the morning. Foundation only, so the tests can run it with swiftc.
 */
struct RemSleep: Equatable {
    /// REM per night, in seconds.
    let seconds: TimeInterval
    /// Its share of the time asleep, 0 to 1.
    let share: Double
    /// The longest REM without a break, in seconds.
    let longest: TimeInterval
    /// How many periods of REM the night had.
    let periods: Double
    /// The nights behind it.
    let nights: Int

    /// 21 % of seven hours' sleep, and GoHealth's own goal.
    static let least: TimeInterval = 90 * 60
    static let goal = SleepScore.remGoal

    /// A break of this long or more divides two periods, as when sleep recordings are scored by hand; a minute is
    /// enough to end the longest REM without a break.
    static let gap: TimeInterval = 15 * 60
    private static let pause: TimeInterval = 60

    /// The REM time in each period of the night, in order.
    static func periods(_ night: SleepNight) -> [TimeInterval] {
        joined(night, within: gap).map { SleepNights.merged($0) }
    }

    /// The night's REM, in time order, in groups with breaks shorter than `within` between them.
    private static func joined(_ night: SleepNight, within: TimeInterval) -> [[DateInterval]] {
        var groups: [[DateInterval]] = []
        var reached = Date.distantPast
        for segment in night.segments.filter({ $0.stage == .rem && $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            let part = DateInterval(start: segment.start, end: segment.end)
            if groups.isEmpty || part.start.timeIntervalSince(reached) >= within { groups.append([part]) } else { groups[groups.count - 1].append(part) }
            reached = max(reached, part.end)
        }
        return groups
    }

    /// nil for a night without sleep stages.
    init?(_ night: SleepNight) {
        guard night.hasStages, night.asleep > 0 else { return nil }
        seconds = night.duration(.rem)
        share = seconds / night.asleep
        longest = Self.joined(night, within: Self.pause).map { SleepNights.merged($0) }.max() ?? 0
        periods = Double(Self.periods(night).count)
        nights = 1
    }

    /// The mean of several nights; nil when none has sleep stages.
    init?(mean nights: [SleepNight]) {
        let measured = nights.compactMap { RemSleep($0) }
        guard !measured.isEmpty else { return nil }
        func mean(_ value: (RemSleep) -> Double) -> Double { measured.reduce(0) { $0 + value($1) } / Double(measured.count) }
        seconds = mean(\.seconds)
        share = mean(\.share)
        longest = mean(\.longest)
        periods = mean(\.periods)
        self.nights = measured.count
    }
}

/// What makes REM good, besides its time.
enum RemMark: Int, CaseIterable, Identifiable {
    case share, longest, periods

    var id: Self { self }

    var title: String {
        switch self {
        case .share: "Av sömnen"
        case .longest: "I sträck"
        case .periods: "REM-pass"
        }
    }

    /// The goal in words.
    var goal: String {
        switch self {
        case .share: "21–30 %"
        case .longest: "minst 30 min"
        case .periods: "minst 4"
        }
    }

    func text(_ rem: RemSleep) -> String {
        switch self {
        case .share: "\(Int((rem.share * 100).rounded())) %"
        case .longest: "\(Int((rem.longest / 60).rounded())) min"
        case .periods:
            rem.nights == 1 || rem.periods == rem.periods.rounded()
                ? "\(Int(rem.periods.rounded()))"
                : String(format: "%.1f", rem.periods).replacingOccurrences(of: ".", with: ",")
        }
    }

    /// How much of the goal it is, 0 to 1, from the number as it is shown. Only a goal that is met gives 1; REM far above
    /// its share, from 41 % of the night, is not a sign of good sleep either.
    func progress(_ rem: RemSleep) -> Double {
        switch self {
        case .share:
            let percent = (rem.share * 100).rounded()
            return percent >= 41 ? 0.99 : min(percent / 21, 1)
        case .longest: return min((rem.longest / 60).rounded() / 30, 1)
        case .periods: return min((rem.periods * 10).rounded() / 40, 1)
        }
    }
}
