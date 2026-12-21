import Charts
import SwiftUI

/**
 A goal from Dagens mål, opened from its column on Aktivitet: Steg, Energi, Distans or PPₘ under Fysisk aktivitet,
 Grounding, Lugn puls or HRV under Återhämtning. Today as a ring against the goal, the streak of days that got there, personal
 bests and the year so far, the days over 30 days, 12 weeks or 12 months, the best weekdays, how the days spread over four
 levels, and every day as a list; PPₘ, the pulse minutes, has its pulse through the day on top. Grounding has only its brain,
 today's sound, the pulse under white noise and all the sounds. Each panel comes alive as it scrolls into view. The days come from Apple Hälsa as HealthStore has
 them, Garmin's steps first while the watch is worn.
 */
struct DailyGoalDetailView: View {
    @ObservedObject var health: HealthStore
    let page: DailyGoalPage
    var isBeta = false
    /// For the pulse zones; 40 when the profile has none.
    var age: Int? = nil
    @ObservedObject private var grounding = GroundingStore.shared

    var body: some View {
        let goal = page.goal(health)
        let log = DailyLog(days: page.days(health, age: age), goal: goal, edges: page.edges(goal), now: .now,
                           calendar: .current)
        ScrollView {
            if page == .grounding {
                GroundingPanel(health: health)
                    .padding([.horizontal, .top], 16)
                    .padding(.bottom, -4)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
            }
            LazyVStack(alignment: .leading, spacing: 12) {
                // Grounding is its own panels alone.
                if page == .grounding {
                    EmptyView()
                } else if log.isEmpty {
                    ContentUnavailableView(page.empty.title, systemImage: page.symbol, description: Text(page.empty.text))
                        .padding(.top, 40)
                } else if !page.hasGoal(health) {
                    ContentUnavailableView("Ditt normala är på väg", systemImage: page.symbol,
                                           description: Text("Målet är ditt eget och visas efter fyra dagar med HRV."))
                        .padding(.top, 40)
                } else {
                    if page == .pulse {
                        PulseDayPanel(health: health, zones: PulseZones(age: age))
                    }
                    GoalTodayPanel(page: page, log: log, extra: page.todayFact(health, age: age))
                        .modifier(PanelEntrance())
                    GoalStreakPanel(page: page, log: log)
                        .modifier(PanelEntrance())
                    GoalRecordsPanel(page: page, log: log)
                        .modifier(PanelEntrance())
                    GoalTrendPanel(page: page, log: log)
                        .modifier(PanelEntrance())
                    GoalWeekdayPanel(page: page, log: log)
                        .modifier(PanelEntrance())
                    GoalLevelsPanel(page: page, log: log)
                        .modifier(PanelEntrance())
                }
                if page != .grounding {
                    allDays
                        .modifier(PanelEntrance())
                }
                if isBeta {
                    Text("Testdata")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await health.refresh() }
        .onAppear { grounding.use(beta: isBeta) }
    }

    /// The plain list of every day, as before, and where the numbers come from.
    @ViewBuilder
    private var allDays: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch page {
            case .steps:
                allDaysLink("Alla dagar") { StepHistoryView(health: health) }
            case .pulse, .calm:
                allDaysLink("Alla pulsmätningar") { HeartRateHistoryView(health: health) }
            case .grounding:
                EmptyView()
            case .energy, .distance, .hrv:
                if let reading = health.readings.first(where: { $0.id == page.historyKey }) {
                    allDaysLink("Alla dagar") { MetricHistoryView(health: health, reading: reading) }
                }
            }
            Text(page == .calm ? CalmPulse.footnote(page.calmRange(health)) : page.footnote)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func allDaysLink<Destination: View>(_ title: String, @ViewBuilder _ destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "list.bullet")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(page.main)
                    .frame(width: 32, height: 32)
                    .background(page.main.opacity(0.1), in: Circle())
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(GoalStyle.ink)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .goalPanel()
        }
        .buttonStyle(.plain)
    }
}

/// What differs between the pages that open from Dagens mål: the goal, the colours, the words and where the days come
/// from. Steg, Energi, Distans and PPₘ under Fysisk aktivitet; Grounding, Lugn puls and HRV under Återhämtning.
enum DailyGoalPage {
    case steps, energy, distance, pulse, grounding, calm, hrv

    var title: String {
        switch self {
        case .steps: "Steg"
        case .energy: "Energi"
        case .distance: "Distans"
        case .pulse: "PPₘ"
        case .grounding: "Grounding"
        case .calm: "Lugn puls"
        case .hrv: "HRV"
        }
    }

    var unit: String {
        switch self {
        case .steps: "steg"
        case .energy: "kcal"
        case .distance: "km"
        case .pulse: "min"
        case .grounding: "ljud"
        case .calm: "tim"
        case .hrv: "ms"
        }
    }

    /// The day's goal. HRV's is personal: the floor of the person's normal, from the 30 days before today.
    @MainActor
    func goal(_ health: HealthStore) -> Double {
        switch self {
        case .steps: 10_000
        case .energy: 500
        case .distance: 8
        case .pulse: PulseZones.goal
        case .grounding: 1
        case .calm: CalmPulse.goal
        // The 50 is never shown: without a normal of the person's own there is no goal yet (see `hasGoal`).
        case .hrv: HRVGoal.target(before: .now, Self.hrvDays(health), calendar: .current) ?? 50
        }
    }

    /// Whether there is a goal to measure against: HRV's comes from the person's own normal, after four days.
    @MainActor
    func hasGoal(_ health: HealthStore) -> Bool {
        self != .hrv || HRVGoal.target(before: .now, Self.hrvDays(health), calendar: .current) != nil
    }

    /// Where the levels above the lowest begin; the last is the goal.
    func edges(_ goal: Double) -> [Double] {
        switch self {
        case .steps: [5_000, 7_500, 10_000]
        case .energy: [200, 350, 500]
        case .distance: [4, 6, 8]
        case .pulse: [4, 7, 10]
        case .grounding: [0.3, 0.6, 1]
        case .calm: [4, 6, 8]
        case .hrv: [(goal * 0.8).rounded(), (goal * 0.9).rounded(), goal.rounded()]
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .energy: "flame.fill"
        case .distance: "point.topleft.down.to.point.bottomright.curvepath"
        case .pulse: "heart.fill"
        case .grounding: "brain.head.profile"
        case .calm: "heart.circle"
        case .hrv: "waveform.path.ecg"
        }
    }

    var main: Color {
        switch self {
        case .steps: BalancePalette.steps
        case .energy: BalancePalette.energy
        case .distance: BalancePalette.distance
        case .pulse: Color(red: 0.86, green: 0.25, blue: 0.33)
        case .grounding: GroundingPalette.main
        case .calm: BalancePalette.restingHeartRate
        case .hrv: BalancePalette.recovery
        }
    }

    var light: Color {
        switch self {
        case .steps: Color(red: 0.38, green: 0.64, blue: 0.98)
        case .energy: Color(red: 0.98, green: 0.66, blue: 0.32)
        case .distance: Color(red: 0.30, green: 0.76, blue: 0.58)
        case .pulse: Color(red: 0.97, green: 0.50, blue: 0.52)
        case .grounding: GroundingPalette.light
        case .calm: Color(red: 1.0, green: 0.55, blue: 0.56)
        case .hrv: Color(red: 0.38, green: 0.85, blue: 0.74)
        }
    }

    /// The chart's step between values on the axis.
    var stride: Double {
        switch self {
        case .steps: 5_000
        case .energy: 250
        case .distance: 2
        case .pulse: 10
        case .grounding: 1
        case .calm: 4
        case .hrv: 20
        }
    }

    /// Decimals shown: distance to a tenth of a kilometre and calm time to a tenth of an hour, the others whole.
    var decimals: Int { self == .distance || self == .calm || self == .grounding ? 1 : 0 }

    /// Whether a sum over days means something; for HRV only the mean does.
    var adds: Bool { self != .hrv }

    /// "8 424", "534", "6,2" or "7,5".
    func format(_ value: Double) -> String {
        guard decimals > 0 else { return DailyLog.number(value) }
        return value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "sv_SE")))
    }

    /// The value with its unit: "1 568 steg", "34 kcal", "1,8 km" or "12 min".
    func quantity(_ value: Double) -> String {
        "\(format(value)) \(unit)"
    }

    /// The value with its unit where the number alone would be unclear: "10 000", "500 kcal", "8 km", "30 min".
    func amount(_ value: Double) -> String {
        self == .steps ? format(value) : quantity(value)
    }

    /// What is left as an amount: "4 min" for Grounding, "24 min" for under an hour of calm pulse, otherwise with the unit.
    func remaining(_ amount: Double) -> String {
        switch self {
        case .grounding: "\(max(Int((amount * 100).rounded(.up)), 1)) % av dagens ljud"
        case .calm where amount < 1: "\(max(Int((amount * 60).rounded(.up)), 1)) min"
        default: quantity(amount)
        }
    }

    /// A week's or a month's value: "kcal/dag", or for HRV "ms i snitt".
    var perDay: String { self == .hrv ? "ms i snitt" : "\(unit)/dag" }

    var empty: (title: String, text: String) {
        switch self {
        case .steps: ("Inga steg ännu", "Steg från telefonen och klockan i Apple Hälsa visas här.")
        case .energy: ("Ingen aktiv energi ännu", "Aktiv energi från klockan och telefonen i Apple Hälsa visas här.")
        case .distance: ("Ingen distans ännu", "Gång och löpning från telefonen och klockan i Apple Hälsa visas här.")
        case .pulse: ("Ingen puls ännu", "Puls från klockan i Apple Hälsa visas här.")
        case .grounding: ("Inget lyssnat ännu", "Spela dagens ljud ovan. Hela ljudet fyller målet.")
        case .calm: ("Ingen puls ännu", "Puls från klockan i Apple Hälsa visas här, natten med.")
        case .hrv: ("Ingen HRV ännu", "HRV visas här när klockan skriver den till Apple Hälsa.")
        }
    }

    var footnote: String {
        switch self {
        case .steps: "Har du en Garmin-klocka räknas klockans steg när du bär den."
        case .energy: "Aktiv energi är det kroppen gör av med utöver vila, enligt klockan och telefonen."
        case .distance: "Distansen är gång och löpning enligt klockan och telefonen; cykling räknas inte här."
        case .pulse: "Minuter med puls över 130 räknas. Målet är minst tio minuter om dagen till att börja med."
        case .grounding: "Dagens ljud räknas när du har lyssnat från början till slut samma dag, med ljud och i den öppna appen."
        case .calm: CalmPulse.footnote(CalmPulse.range)
        case .hrv: "Målet är ditt eget normala: snittet de senaste 30 dagarna minus en halv standardavvikelse. Sömn, vila och lugn andning höjer HRV."
        }
    }

    /// "Redan fler steg än 19 av dina senaste 30 dagar."
    func beaten(_ count: Int, of days: Int) -> String {
        let more = switch self {
        case .steps: "Redan fler steg än"
        case .energy, .grounding: "Redan mer än"
        case .distance: "Redan längre än"
        case .pulse: "Redan fler PPₘ än"
        case .calm: "Redan mer lugn puls än"
        case .hrv: "Högre än"
        }
        return count == days ? "\(more) alla dina senaste \(days) dagar." : "\(more) \(count) av dina senaste \(days) dagar."
    }

    /// What is left of today's goal as something to do. A brisk walk is about 100 steps, 4,5 kcal above rest and 5 km
    /// an hour for an adult.
    func left(_ amount: Double) -> String {
        switch self {
        case .steps:
            "\(format(amount)) steg kvar · ca \(DailyLog.minutes(amount, perMinute: 100)) min promenad"
        case .energy:
            "\(format(amount)) kcal kvar · ca \(DailyLog.minutes(amount, perMinute: 4.5)) min rask promenad"
        case .distance:
            "\(format(amount)) km kvar · ca \(DailyLog.minutes(amount, perMinute: 5.0 / 60)) min promenad"
        case .pulse:
            "\(quantity(amount)) kvar med puls över 130 · till exempel löpning, cykling eller intervaller"
        case .grounding:
            "\(remaining(amount)) kvar att lyssna idag"
        case .calm:
            "\(remaining(amount)) kvar · natten och lugna stunder räknas"
        case .hrv:
            "\(quantity(amount)) under ditt normala · vila och sov gott i natt"
        }
    }

    /// "Under 5 000", "5 000–7 499" or "10 000 eller fler", with the unit for all but steps.
    func range(_ level: DailyLog.Level, in log: DailyLog) -> String {
        let suffix = self == .steps ? "" : " \(unit)"
        // The last value still in a level: one step, or a tenth of a kilometre or an hour, under the next.
        let below = { (edge: Double) in format(edge - (decimals > 0 ? 0.1 : 1)) }
        switch log.range(level) {
        case (nil, let edge?): return "Under \(format(edge))\(suffix)"
        case (let from?, let edge?): return "\(format(from))–\(below(edge))\(suffix)"
        case (let from?, nil): return "\(format(from))\(suffix) eller \(self == .hrv ? "högre" : "fler")"
        default: return ""
        }
    }

    func name(_ level: DailyLog.Level) -> String {
        switch (self, level) {
        case (.grounding, .low): "Knappt"
        case (.grounding, .some): "En stund"
        case (.grounding, .active): "Nästan"
        case (.grounding, .goal): "Hela målet"
        case (.calm, .low): "Lite vila"
        case (.calm, .some): "Viss vila"
        case (.calm, .active): "God vila"
        case (.calm, .goal): "Full vila"
        case (.hrv, .low): "Låg"
        case (.hrv, .some): "Under normalt"
        case (.hrv, .active): "Nära normalt"
        case (.hrv, .goal): "Normalt"
        case (_, .low): "Låg"
        case (_, .some): "Måttlig"
        case (_, .active): "Aktiv"
        case (_, .goal): "Mycket aktiv"
        }
    }

    /// The levels panel's title.
    var levelsTitle: String {
        switch self {
        case .grounding: "Lyssnande"
        case .calm: "Vila"
        case .hrv: "Återhämtning"
        default: "Aktivitetsnivå"
        }
    }

    /// The weekday panel's words for the highest and the lowest weekday.
    var weekdayWords: (most: String, least: String) {
        switch self {
        case .grounding: ("Mest lyssnat", "Minst")
        case .calm: ("Mest vila", "Minst vila")
        case .hrv: ("Högst", "Lägst")
        default: ("Mest aktiv", "Lugnast")
        }
    }

    func color(_ level: DailyLog.Level) -> Color {
        switch (self, level) {
        case (.steps, .low): Color(red: 0.86, green: 0.88, blue: 0.92)
        case (.steps, .some): Color(red: 0.70, green: 0.79, blue: 0.94)
        case (.energy, .low): Color(red: 0.93, green: 0.89, blue: 0.86)
        case (.energy, .some): Color(red: 0.97, green: 0.81, blue: 0.67)
        case (.distance, .low): Color(red: 0.86, green: 0.91, blue: 0.89)
        case (.distance, .some): Color(red: 0.66, green: 0.85, blue: 0.76)
        case (.pulse, .low), (.calm, .low): Color(red: 0.93, green: 0.88, blue: 0.89)
        case (.pulse, .some), (.calm, .some): Color(red: 0.96, green: 0.76, blue: 0.77)
        case (.grounding, .low): Color(red: 0.90, green: 0.88, blue: 0.95)
        case (.grounding, .some): Color(red: 0.80, green: 0.75, blue: 0.95)
        case (.hrv, .low): Color(red: 0.86, green: 0.91, blue: 0.91)
        case (.hrv, .some): Color(red: 0.64, green: 0.86, blue: 0.84)
        case (_, .active): light
        case (_, .goal): main
        }
    }

    /// A chart bar: the level's colour, and a gradient for a day at the goal.
    func bar(_ level: DailyLog.Level) -> AnyShapeStyle {
        level == .goal
            ? AnyShapeStyle(LinearGradient(colors: [light, main], startPoint: .top, endPoint: .bottom))
            : AnyShapeStyle(color(level))
    }

    /// The days from HealthStore: steps with Garmin first, the day's active energy or distance, the pulse minutes or
    /// calm hours from the watch's pulse, the day's mean HRV, or the sounds heard on this phone.
    @MainActor
    func days(_ health: HealthStore, age: Int?) -> [(date: Date, value: Double)] {
        func history(_ key: String) -> [(date: Date, value: Double)] {
            (health.metricHistory[key] ?? []).compactMap { entry in entry.numericValue.map { (entry.date, $0) } }
        }
        switch self {
        case .steps: return health.stepHistory.map { ($0.date, $0.count) }
        case .energy: return history("active-energy")
        case .distance: return history("distance")
        case .pulse:
            return health.pulseMinutesByDay(age: age).map { ($0.key, $0.value) }
        case .calm:
            return health.keep("calm days") {
                let samples = health.heartRateHistory.map { PulseSample(date: $0.date, bpm: $0.beatsPerMinute) }
                return CalmPulse.days(samples, resting: Self.restingNormal(health), calendar: .current).map { ($0.key, $0.value) }
            }
        case .hrv:
            return Self.hrvDays(health).map { ($0.key, $0.value) }
        case .grounding:
            return GroundingStore.shared.log.days(calendar: .current)
        }
    }

    /// The mean HRV of each day, from every reading Apple Hälsa has.
    @MainActor
    static func hrvDays(_ health: HealthStore) -> [Date: Double] {
        let samples = (health.metricHistory["hrv"] ?? []).compactMap { entry in entry.numericValue.map { (entry.date, $0) } }
        return HRVGoal.days(samples, calendar: .current)
    }

    /// The person's normal resting pulse, day by day.
    @MainActor
    static func restingNormal(_ health: HealthStore) -> RestingNormal {
        health.keep("resting normal") {
            let samples: [(date: Date, value: Double)] = health.restingHeartRateHistory.isEmpty
                ? (health.metricHistory["resting-heart-rate"] ?? []).compactMap { entry in entry.numericValue.map { (entry.date, $0) } }
                : health.restingHeartRateHistory.map { ($0.date, $0.beatsPerMinute) }
            return RestingNormal(samples, calendar: .current)
        }
    }

    /// The calm pulse today.
    @MainActor
    func calmRange(_ health: HealthStore) -> ClosedRange<Double> {
        CalmPulse.range(normal: Self.restingNormal(health).mean(before: Calendar.current.startOfDay(for: .now)))
    }

    /// The day's list as before.
    var historyKey: String? {
        switch self {
        case .energy: "active-energy"
        case .distance: "distance"
        case .hrv: "hrv"
        default: nil
        }
    }

    /// A third number for today beside the goal and the average: the distance walked, the minutes trained, the steps,
    /// the highest or lowest pulse, or the person's normal HRV.
    @MainActor
    func todayFact(_ health: HealthStore, age: Int?) -> (title: String, value: String)? {
        let calendar = Calendar.current
        switch self {
        case .steps:
            guard let kilometers = health.metricHistory["distance"]?
                .first(where: { calendar.isDateInToday($0.date) })?.numericValue else { return nil }
            return ("Distans idag", DailyGoalPage.distance.amount(kilometers))
        case .energy:
            let minutes = health.workouts
                .filter { $0.start.map(calendar.isDateInToday) ?? false }
                .compactMap(\.minutes)
            return minutes.isEmpty ? nil : ("Träning idag", "\(Int(minutes.reduce(0, +).rounded())) min")
        case .pulse:
            let start = calendar.startOfDay(for: .now)
            guard let peak = health.pulse(from: start, to: .distantFuture).map(\.bpm).max() else { return nil }
            return ("Högsta puls idag", "\(Int(peak.rounded()))")
        case .calm:
            let start = calendar.startOfDay(for: .now)
            guard let lowest = health.pulse(from: start, to: .distantFuture).map(\.bpm).min() else { return nil }
            return ("Lägsta puls idag", "\(Int(lowest.rounded())) slag/min")
        case .distance:
            guard let steps = health.stepHistory.first(where: { calendar.isDateInToday($0.date) })?.count else { return nil }
            return ("Steg idag", DailyLog.number(steps))
        case .hrv:
            // The usual band: the mean plus and minus a standard deviation over the 30 days before today.
            let days = Self.hrvDays(health)
            let start = calendar.startOfDay(for: .now)
            let earliest = calendar.date(byAdding: .day, value: -30, to: start) ?? start
            let prior = days.filter { $0.key < start && $0.key >= earliest }.map(\.value)
            guard prior.count >= 4 else { return nil }
            let mean = prior.reduce(0, +) / Double(prior.count)
            let sd = (prior.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(prior.count - 1)).squareRoot()
            return ("Ditt normala", "\(format(mean - sd))–\(format(mean + sd)) ms")
        case .grounding:
            return nil
        }
    }

    /// A third number for the year beside the total and the days at the goal.
    func yearFact(_ year: (total: Double, goalDays: Int, days: Int)) -> (value: String, title: String) {
        switch self {
        case .steps:
            // About 0,75 m a step for an adult.
            ("ca \(DailyLog.number(year.total * 0.00075)) km", "till fots")
        case .hrv:
            ("\(year.days)", "dagar med mätning")
        default:
            (amount(year.total / Double(max(year.days, 1))), "om dagen i snitt")
        }
    }
}

private extension CalmPulse {
    static func footnote(_ range: ClosedRange<Double>) -> String {
        "Timmar med puls mellan \(Int(range.lowerBound)) och \(Int(range.upperBound))\(range == Self.range ? "" : ", anpassat efter din vilopuls"). Sju timmars sömn, då pulsen sjunker, och en lugn timme vaken fyller målet."
    }
}

private extension Locale {
    static let swedishGoal = Locale(identifier: "sv_SE")
}

private enum DayName {
    /// "Idag", "Igår" or "lör 12 jul.".
    static func of(_ date: Date, log: DailyLog) -> String {
        if log.calendar.isDate(date, inSameDayAs: log.now) { return "Idag" }
        if log.calendar.isDate(date, inSameDayAs: log.day(1)) { return "Igår" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(.swedishGoal))
    }

    static func short(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(.swedishGoal))
    }
}

// MARK: - Today

private struct GoalTodayPanel: View {
    let page: DailyGoalPage
    let log: DailyLog
    /// A third number beside the goal and the average.
    let extra: (title: String, value: String)?
    @State private var shown: CGFloat = 0

    var body: some View {
        let value = log.todayValue
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Idag")
                Spacer()
                Text(log.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(.swedishGoal)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .center, spacing: 22) {
                ZStack {
                    ProgressRing(progress: value / log.goal * shown, color: page.main, lineWidth: 18, startColor: page.light)
                    VStack(spacing: -1) {
                        CountingText(value: value * shown, grouped: true, decimals: page.decimals)
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(page.unit)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 100)
                }
                .frame(width: 150, height: 150)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(page.format(value)) av \(page.format(log.goal)) \(page.unit) i dag")

                VStack(alignment: .leading, spacing: 13) {
                    fact("Mål", page.amount(log.goal))
                    if let average = log.average(30) {
                        fact("Snitt, 30 dagar", page.amount(average))
                    }
                    if let extra {
                        fact(extra.title, extra.value)
                    }
                }
                Spacer(minLength: 0)
            }

            milestone(value)

            let beaten = log.beaten(30)
            if beaten.beaten > 0 {
                HStack(spacing: 7) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .foregroundStyle(DetailPalette.better)
                    Text(page.beaten(beaten.beaten, of: beaten.of))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.3))
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }

    private func milestone(_ value: Double) -> some View {
        let left = log.goal - value
        let symbol = left <= 0 ? "checkmark.seal.fill" : page.symbol
        let text = left <= 0
            ? (value > log.goal ? "Dagens mål är nått · \(page.quantity(-left)) extra" : "Dagens mål är nått")
            : page.left(left)
        return HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(text)
                .lineLimit(2)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(page.main)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(page.main.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Streak

private struct GoalStreakPanel: View {
    let page: DailyGoalPage
    let log: DailyLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let streak = log.streak
        let goal = page.quantity(log.goal)
        VStack(alignment: .leading, spacing: 14) {
            PanelLabel("Svit")
            HStack(spacing: 14) {
                StreakFlame(shown: shown)
                VStack(alignment: .leading, spacing: 2) {
                    Text(streak.current > 0 ? "\(DailyLog.days(streak.current)) i rad" : "Starta en svit")
                        .font(.title3.weight(.bold))
                    Text(streak.current > 0 ? "med minst \(goal) om dagen" : "Nå \(goal) på en dag")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if streak.best > 0 || streak.current > 0 {
                StreakBar(current: streak.current, best: streak.best, pending: !streak.includesToday,
                          partial: log.todayValue / log.goal, shown: shown, unit: "dagar")
            }
            Text(note(streak))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.2))
    }

    private func note(_ streak: DailyLog.Streak) -> String {
        let left = page.remaining(log.goal - log.todayValue)
        if !streak.includesToday {
            return streak.current > 0
                ? "Håll sviten vid liv: \(left) kvar idag."
                : "\(left) kvar idag för att starta en svit."
        }
        if streak.current >= streak.best { return "Din längsta svit hittills." }
        return "\(DailyLog.days(streak.best - streak.current)) kvar till ditt rekord."
    }
}

// MARK: - Personal bests

private struct GoalRecordsPanel: View {
    let page: DailyGoalPage
    let log: DailyLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let records = log.records
        let streak = log.streak
        let year = log.year
        let extra = page.yearFact(year)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Personbästa")
                Spacer()
                Text(span)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                    RecordTile(symbol: symbol(record.kind), title: record.kind.title, value: value(record),
                               detail: detail(record), badge: badge(record, streak), index: index, ongoingColor: page.main)
                }
            }

            if year.days > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("I år")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if page.adds {
                            stat(DailyLog.compact(year.total * shown), page.unit)
                        } else {
                            stat(page.format(year.total / Double(max(year.days, 1)) * shown), page.perDay)
                        }
                        stat(shown < 1 ? " " : extra.value, extra.title)
                        stat("\(Int((Double(year.goalDays) * shown).rounded()))", "dagar över målet")
                    }
                }
                .padding(.top, 2)
            }
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.2))
    }

    /// How far back the bests reach.
    private var span: String {
        guard let oldest = log.days.keys.min() else { return "" }
        if oldest < log.day(330) { return "Senaste året" }
        return "Sedan " + DayName.short(oldest)
    }

    private func symbol(_ kind: DailyLog.RecordKind) -> String {
        switch kind {
        case .bestDay: page.symbol
        case .bestWeek: "calendar"
        case .bestMonth: "star.fill"
        case .longestStreak: "flame.fill"
        }
    }

    private func value(_ record: DailyLog.Record) -> (String, String) {
        switch record.kind {
        case .bestDay: (page.format(record.value), page.unit)
        case .bestWeek, .bestMonth: (page.format(record.value), page.perDay)
        case .longestStreak: ("\(Int(record.value))", record.value == 1 ? "dag" : "dagar")
        }
    }

    private func detail(_ record: DailyLog.Record) -> String {
        switch record.kind {
        case .bestDay:
            return DayName.of(record.date, log: log)
        case .bestWeek:
            return "Vecka \(log.calendar.component(.weekOfYear, from: record.date))"
        case .bestMonth:
            return record.date.formatted(.dateTime.month(.wide).year().locale(.swedishGoal))
        case .longestStreak:
            let first = log.calendar.date(byAdding: .day, value: -(Int(record.value) - 1), to: record.date) ?? record.date
            let sameMonth = log.calendar.isDate(first, equalTo: record.date, toGranularity: .month)
            let start = sameMonth ? "\(log.calendar.component(.day, from: first))" : DayName.short(first)
            return "\(start)–\(DayName.short(record.date))"
        }
    }

    private func badge(_ record: DailyLog.Record, _ streak: DailyLog.Streak) -> RecordTile.Badge? {
        if record.kind == .longestStreak { return streak.current >= streak.best && streak.current > 0 ? .ongoing : nil }
        return record.isNew ? .new : nil
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Over time

private struct GoalTrendPanel: View {
    private enum Span: String, CaseIterable, Identifiable {
        case days = "30 dagar"
        case weeks = "12 veckor"
        case months = "12 mån"

        var id: Self { self }
    }

    let page: DailyGoalPage
    let log: DailyLog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var span = Span.days
    @State private var shown: CGFloat = 0
    @State private var selection: String?

    var body: some View {
        let bars = bars(span)
        let names = bars.map { name($0, span) }
        let labelled = Set(names.enumerated().filter { (names.count - 1 - $0.offset) % (span == .days ? 7 : 3) == 0 }.map(\.element))
        let means = span == .days ? DailyLog.trailingMean(bars, window: 7) : []
        let top = max(log.goal * 1.25, (bars.compactMap(\.value).max() ?? 0) * 1.1)
        let selected = names.firstIndex { $0 == selection }.map { bars[$0] }
        VStack(alignment: .leading, spacing: 14) {
            PanelLabel("\(page.title) över tid")
            picker
            summary(bars, selected: selected)

            Chart {
                ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                    if let value = bar.value {
                        BarMark(x: .value("Period", names[index]), y: .value(page.title, value * shown), width: .ratio(0.62))
                            .cornerRadius(span == .days ? 2 : 3)
                            .foregroundStyle(page.bar(log.level(value)))
                            .opacity(selected == nil || selected?.id == bar.id ? 1 : 0.35)
                    }
                }
                ForEach(Array(means.enumerated()), id: \.offset) { index, mean in
                    if let mean {
                        LineMark(x: .value("Period", names[index]), y: .value("Snitt", mean * shown))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(GoalStyle.ink.opacity(0.75))
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    }
                }
                RuleMark(y: .value("Mål", log.goal))
                    .foregroundStyle(GoalStyle.ink.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .chartXScale(domain: names)
            .chartYScale(domain: 0...top)
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let name = value.as(String.self), labelled.contains(name) {
                            Text(name)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .stride(by: page.stride)) { value in
                    AxisGridLine().foregroundStyle(GoalStyle.hairline)
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(DailyLog.number(number))
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                // A tap shows a bar in the summary; a second tap goes back to the average.
                GeometryReader { geometry in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame,
                                  let name: String = proxy.value(atX: location.x - geometry[plot].minX),
                                  let index = names.firstIndex(of: name), bars[index].value != nil else { return }
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selection = selection == name ? nil : name
                            }
                        }
                }
            }
            .frame(height: 190)
            .accessibilityLabel("\(page.title) \(span.rawValue)")

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8, alignment: .leading)], alignment: .leading,
                      spacing: 6) {
                ForEach(DailyLog.Level.allCases.reversed()) { level in
                    legend(page.bar(level), page.name(level))
                }
                HStack(spacing: 5) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 4))
                        path.addLine(to: CGPoint(x: 14, y: 4))
                    }
                    .stroke(GoalStyle.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: 14, height: 8)
                    Text("Mål \(page.format(log.goal))")
                }
                if span == .days {
                    HStack(spacing: 5) {
                        Capsule().fill(GoalStyle.ink.opacity(0.75)).frame(width: 14, height: 2)
                        Text("7 dagars snitt")
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.0))
    }

    private var picker: some View {
        HStack(spacing: 0) {
            ForEach(Span.allCases) { choice in
                let isOn = choice == span
                Button {
                    guard choice != span else { return }
                    selection = nil
                    span = choice
                    guard !reduceMotion else { return }
                    // The new bars start flat and rise once they are drawn.
                    shown = 0
                    DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.8)) { shown = 1 } }
                } label: {
                    Text(choice.rawValue)
                        .font(.footnote.weight(isOn ? .semibold : .regular))
                        .foregroundStyle(isOn ? .white : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background {
                            if isOn { Capsule().fill(GoalStyle.ink) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(GoalStyle.page, in: Capsule())
    }

    private func bars(_ span: Span) -> [DailyLog.Bar] {
        switch span {
        case .days: log.daily(30)
        case .weeks: log.periods(.weekOfYear, 12)
        case .months: log.periods(.month, 12)
        }
    }

    /// "9 dec.", "v. 47" or "jul" — unique within the chart, so a bar keeps its own slot.
    private func name(_ bar: DailyLog.Bar, _ span: Span) -> String {
        switch span {
        case .days: DayName.short(bar.start)
        case .weeks: "v. \(log.calendar.component(.weekOfYear, from: bar.start))"
        case .months: bar.start.formatted(.dateTime.month(.abbreviated).locale(.swedishGoal))
        }
    }

    @ViewBuilder
    private func summary(_ bars: [DailyLog.Bar], selected: DailyLog.Bar?) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            if let selected, let value = selected.value {
                Text(page.format(value))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(span == .days ? "\(page.unit) · \(DayName.of(selected.start, log: log))"
                                   : "\(page.perDay) · \(name(selected, span))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if value >= log.goal {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(page.main)
                }
            } else {
                // Whole days, weeks or months: the one going on is left out, as in the average at the top.
                let values = bars.dropLast().compactMap(\.value)
                let mean = span == .days ? (log.average(30) ?? 0)
                                         : values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
                Text(page.format(mean))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(page == .hrv ? page.perDay : "\(page.unit)/dag i snitt")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if span == .days, let change = log.change(30), change.before > 0 {
                    ChangeChip(percent: Int(((change.recent - change.before) / change.before * 100).rounded()),
                               label: "mot de 30 dagarna innan")
                }
            }
        }
    }

    private func legend(_ style: AnyShapeStyle, _ title: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(style).frame(width: 8, height: 8)
            Text(title)
        }
    }
}

// MARK: - Weekdays

private struct GoalWeekdayPanel: View {
    let page: DailyGoalPage
    let log: DailyLog
    @State private var shown: CGFloat = 0

    private static let short = ["mån", "tis", "ons", "tors", "fre", "lör", "sön"]
    private static let long = ["måndag", "tisdag", "onsdag", "torsdag", "fredag", "lördag", "söndag"]

    var body: some View {
        let means = log.weekdays(weeks: 12)
        let known = means.enumerated().compactMap { index, mean in mean.map { (index, $0) } }
        let most = known.max { $0.1 < $1.1 }
        let least = known.min { $0.1 < $1.1 }
        let top = max(known.map(\.1).max() ?? 1, 1)
        let height: CGFloat = 110
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Veckodagar")
                Spacer()
                Text("12 veckor")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let most, let least {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(page.weekdayWords.most)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(Self.long[most.0].capitalized)
                            .font(.title3.weight(.bold))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(page.weekdayWords.least)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(Self.long[least.0].capitalized)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    let mean = means[index]
                    let isMost = most?.0 == index
                    VStack(spacing: 6) {
                        Text(mean.map { page.format($0) } ?? "–")
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(isMost ? page.main : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.black.opacity(0.035))
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isMost
                                      ? AnyShapeStyle(LinearGradient(colors: [page.light, page.main],
                                                                     startPoint: .top, endPoint: .bottom))
                                      : AnyShapeStyle(page.main.opacity(0.28)))
                                .frame(height: height * CGFloat((mean ?? 0) / top) * shown)
                        }
                        .frame(width: 26, height: height)
                        Text(Self.short[index])
                            .font(.caption2.weight(isMost ? .bold : .regular))
                            .foregroundStyle(isMost ? GoalStyle.ink : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Self.long[index]): \(mean.map { page.format($0) } ?? "inga") \(page.unit) i snitt")
                }
            }
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.0))
    }
}

// MARK: - Levels

private struct GoalLevelsPanel: View {
    let page: DailyGoalPage
    let log: DailyLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let counts = log.levels(90)
        let total = max(counts.values.reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel(page.levelsTitle)
                Spacer()
                Text("90 dagar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(DailyLog.Level.allCases.reversed()) { level in
                        let share = CGFloat(counts[level] ?? 0) / CGFloat(total)
                        if share > 0 {
                            Rectangle()
                                .fill(page.color(level))
                                .frame(width: max(0, (geometry.size.width - 6) * share * shown))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .clipShape(Capsule())
            }
            .frame(height: 16)
            .background(Color.black.opacity(0.04), in: Capsule())
            .accessibilityHidden(true)

            VStack(spacing: 9) {
                ForEach(DailyLog.Level.allCases.reversed()) { level in
                    let count = counts[level] ?? 0
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3).fill(page.color(level)).frame(width: 10, height: 10)
                        Text(page.name(level))
                            .font(.caption.weight(.semibold))
                        Text(page.range(level, in: log))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Text(DailyLog.days(count))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                        Text("\(Int((Double(count) / Double(total) * 100).rounded())) %")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.0))
    }
}
