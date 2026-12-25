import Charts
import SwiftUI

// MARK: - Grades, periods and sources

private enum HealthGrade: String, CaseIterable {
    case a = "A", b = "B", c = "C", d = "D", e = "E"

    struct Example: Identifiable {
        let title: String
        let detail: String
        var id: String { title }
    }

    var title: String {
        switch self {
        case .a: "Toppnivå"
        case .b: "Stabil grund"
        case .c: "Flera förändringar att följa"
        case .d: "Tydliga förändringar över tid"
        case .e: "Stora förändringar över tid"
        }
    }

    var examples: [Example] {
        switch self {
        case .a:
            [
                .init(title: "Blodproverna ligger inom referens",
                      detail: "Blodvärdena är inom referensintervallen. Utan blodprover med bra resultat går det inte att få A."),
                .init(title: "Toppnivå månad efter månad",
                      detail: "Låg och stabil Vp(natt), hög pulsvariation, jämn sömn och regelbunden rörelse över hela perioden.")
            ]
        case .b:
            [
                .init(title: "Mer rörelse, ojämn sömn",
                      detail: "Stegen har blivit fler över året, medan den genomsnittliga sömntiden varierar mellan månaderna."),
                .init(title: "Stabil Vp(natt), varierande aktivitet",
                      detail: "Vp(natt) följer det vanliga mönstret. Aktiva veckor varvas med lugnare veckor.")
            ]
        case .c:
            [
                .init(title: "Sömnen har blivit kortare",
                      detail: "Flera nätter i veckan är kortare än vanligt och veckosnittet har sjunkit gradvis."),
                .init(title: "Mindre rörelse under flera veckor",
                      detail: "Vardagsstegen har minskat under en längre period, samtidigt som sömnrytmen har blivit mer ojämn.")
            ]
        case .d:
            [
                .init(title: "Sömn och aktivitet har minskat samtidigt",
                      detail: "Både sömntiden och den vardagliga rörelsen ligger under de egna tidigare nivåerna i flera veckor."),
                .init(title: "Vp(natt) och pulsvariation har förändrats",
                      detail: "Vp(natt) ligger högre och pulsvariationen lägre än vanligt under samma period.")
            ]
        case .e:
            [
                .init(title: "Flera områden har försämrats",
                      detail: "Sömn, Vp(natt) och aktivitet ligger tydligt under dina tidigare nivåer under en längre period."),
                .init(title: "Värden att ta upp med vården",
                      detail: "Flera blodvärden ligger utanför referensintervallen. Vårdteamet kan hjälpa dig vidare.")
            ]
        }
    }

    var position: Double {
        switch self {
        case .a: 1
        case .b: 0.8
        case .c: 0.6
        case .d: 0.4
        case .e: 0.2
        }
    }

    /// A is the top tier: the best tenth, and never without blood tests with good results.
    var isTop: Bool { self == .a }
}

/// What a scan covers: the week on an ordinary Sunday, the whole month on the last Sunday of the month.
private enum HealthGradePeriod: String, CaseIterable, Identifiable, Codable {
    case week, month, yearToDate

    var id: Self { self }

    /// The results open on this year so far. Early in January the year is only days old, so then on the last month.
    static func standard(now: Date = .now, calendar: Calendar = .current) -> HealthGradePeriod {
        daysThisYear(now: now, calendar: calendar) < 30 ? .month : .yearToDate
    }

    /// Days of this year so far, today included.
    static func daysThisYear(now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.ordinality(of: .day, in: .year, for: now) ?? 1
    }

    var title: String {
        switch self {
        case .week: "Veckan"
        case .month: "Hela månaden"
        case .yearToDate: "Hittills i år"
        }
    }

    /// "Jag har gått igenom din hälsa den här månaden."
    var recent: String {
        switch self {
        case .week: "den senaste veckan"
        case .month: "den här månaden"
        case .yearToDate: "hittills i år"
        }
    }

    /// The start of the period in a comparison: "fler steg än i början av året".
    var start: String {
        switch self {
        case .week: "i början av veckan"
        case .month: "i början av månaden"
        case .yearToDate: "i början av året"
        }
    }

    var over: String {
        switch self {
        case .week: "under veckan"
        case .month: "under månaden"
        case .yearToDate: "hittills i år"
        }
    }

    var trendStart: String {
        switch self {
        case .week: "7 dagar sedan"
        case .month: "Månadens början"
        case .yearToDate: "1 januari"
        }
    }

    var days: Int {
        switch self {
        case .week: 7
        case .month: 30
        case .yearToDate: Self.daysThisYear()
        }
    }
}

// MARK: - When a scan unlocks, and the scans kept

/**
 The scan unlocks once a week, on Sunday, and covers that week. On the last Sunday of the month it covers the whole
 month instead, for an overall assessment. The patient only presses the button; the period follows from the day.
 Any other day, and once Sunday's scan is done, the page offers the saved results instead.
 */
private struct HealthGradeSchedule {
    var calendar = Calendar.current

    func isSunday(_ date: Date) -> Bool {
        calendar.component(.weekday, from: date) == 1
    }

    /// A Sunday a week later falls in the next month.
    func isLastSundayOfMonth(_ date: Date) -> Bool {
        guard isSunday(date), let nextWeek = calendar.date(byAdding: .day, value: 7, to: date) else { return false }
        return !calendar.isDate(nextWeek, equalTo: date, toGranularity: .month)
    }

    func period(on date: Date) -> HealthGradePeriod {
        isLastSundayOfMonth(date) ? .month : .week
    }

    /// Today's scan is open if it is Sunday and no real scan was made today. Demo scans never use it up.
    func isUnlocked(on date: Date, scans: [HealthGradeScan]) -> Bool {
        isSunday(date) && !scans.contains { !$0.isDemo && calendar.isDate($0.date, inSameDayAs: date) }
    }

    /// The next Sunday after today.
    func nextUnlock(after date: Date) -> Date {
        calendar.nextDate(after: calendar.startOfDay(for: date).addingTimeInterval(1),
                          matching: DateComponents(weekday: 1), matchingPolicy: .nextTime) ?? date
    }
}

/// A finished scan, kept on this iPhone per account so the results stay until the next Sunday.
/// The values are still the example report for the period; the scan stores what it covered and when.
private struct HealthGradeScan: Codable, Identifiable, Equatable {
    var id = UUID()
    let date: Date
    let period: HealthGradePeriod
    let grade: String
    /// Started with the demo button, outside the Sunday schedule.
    var isDemo = false

    private static let locale = Locale(identifier: "sv_SE")

    /// "Vecka 48" or "November".
    var title: String {
        switch period {
        case .month, .yearToDate:
            date.formatted(.dateTime.month(.wide).locale(Self.locale)).capitalized(with: Self.locale)
        case .week:
            "Vecka \(Calendar(identifier: .iso8601).component(.weekOfYear, from: date))"
        }
    }

    /// "Söndag 23 nov." or "Hela månaden · 30 nov."; a demo scan says the day it was actually made.
    var subtitle: String {
        let day = date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Self.locale))
        let base = period == .week
            ? day.prefix(1).uppercased() + day.dropFirst()
            : "Hela månaden · \(date.formatted(.dateTime.day().month(.abbreviated).locale(Self.locale)))"
        return isDemo ? "\(base) · Demo" : base
    }

    static func load(_ store: UserDefaults, key: String) -> [HealthGradeScan] {
        guard let data = store.data(forKey: key),
              let scans = try? JSONDecoder().decode([HealthGradeScan].self, from: data) else { return [] }
        return scans.sorted { $0.date > $1.date }
    }

    static func save(_ scans: [HealthGradeScan], _ store: UserDefaults, key: String) {
        // A year and a bit of weekly scans is plenty to look back on.
        guard let data = try? JSONEncoder().encode(Array(scans.prefix(60))) else { return }
        store.set(data, forKey: key)
    }
}

private enum HealthGradeSource: CaseIterable {
    case sleep, pulse, breathing, activity, nutrition, glucose, bloodTests, imaging, recovery, vaccinations

    /// The order of the scan: the watch first, then the meals and the glucose sensor, then the journal, and the blood
    /// tests last since they decide whether A is possible.
    static let scanOrder: [HealthGradeSource] = [.sleep, .pulse, .recovery, .breathing, .activity, .nutrition, .glucose,
                                                 .imaging, .vaccinations, .bloodTests]

    var title: String {
        switch self {
        case .sleep: "Sömn"
        case .pulse: "Vp(natt)"
        case .breathing: "Andningsfrekvens"
        case .activity: "Fysisk aktivitet"
        case .nutrition: "Kost"
        case .glucose: "Blodsocker"
        case .bloodTests: "Blodprover"
        case .imaging: "Röntgen"
        case .recovery: "Pulsvariation (HRV)"
        case .vaccinations: "Vaccinationer"
        }
    }

    var hudTitle: String {
        switch self {
        case .sleep: "Sömn"
        case .pulse: "Vp(natt)"
        case .breathing: "Andning"
        case .activity: "Aktivitet"
        case .nutrition: "Kost"
        case .glucose: "Blodsocker"
        case .bloodTests: "Blodprover"
        case .imaging: "Röntgen"
        case .recovery: "HRV"
        case .vaccinations: "Vaccin"
        }
    }

    /// What the scanner reads, shown while it reads it.
    var measures: String {
        switch self {
        case .sleep: "Hur länge du sover, när du somnar och hur jämn rytmen är."
        case .pulse: "Snittpulsen medan du sover, natt för natt, jämfört med din egen normalnivå."
        case .recovery: "Pulsvariationen, ett mått på hur väl kroppen återhämtar sig."
        case .breathing: "Antal andetag per minut medan du sover."
        case .activity: "Steg, aktiva minuter och hur regelbundet du rör dig."
        case .nutrition: "Näringen i dina fotograferade måltider, mot rekommendationerna."
        case .glucose: "Blodsockret dygnet runt från sensorn på vänster axel."
        case .imaging: "Svaren från dina röntgenundersökningar i journalen."
        case .vaccinations: "Ditt vaccinationsskydd jämfört med rekommendationerna."
        case .bloodTests: "Dina blodvärden mot referensintervallen. Krävs för betyg A."
        }
    }

    var unit: String {
        switch self {
        case .sleep, .breathing: "nätter"
        case .pulse: "pulsmätningar"
        case .recovery: "HRV-mätningar"
        case .activity: "dagar"
        case .nutrition: "näringsvärden"
        case .glucose: "glukosvärden"
        case .imaging: "undersökningar"
        case .vaccinations: "doser"
        case .bloodTests: "analyser"
        }
    }

    /// Under the settled value on the scanner's callout: what the average was drawn from, or where the entry is from.
    func settledCaption(_ count: Int) -> String {
        switch self {
        case .sleep, .breathing: "Snitt · \(grouped(count)) nätter"
        case .activity: "Snitt · \(grouped(count)) dagar"
        case .nutrition: "Kostbetyg · \(grouped(count)) värden"
        case .glucose: "Tid i mål · \(grouped(count)) värden"
        case .pulse, .recovery: "Snitt · \(grouped(count)) mätn."
        case .bloodTests: "\(grouped(count)) analyser"
        case .imaging, .vaccinations: "Från journalen"
        }
    }

    func dataPoints(_ period: HealthGradePeriod) -> Int {
        switch self {
        case .sleep, .breathing, .activity: period.days
        // Three meals a day with 28 nutrients each.
        case .nutrition: period.days * 3 * 28
        // A reading every five minutes.
        case .glucose: period.days * 288
        case .pulse: period.days * 168
        case .recovery: period.days * 6
        case .imaging: 3
        case .vaccinations: 6
        case .bloodTests: 38
        }
    }

    var symbol: String {
        switch self {
        case .sleep: "moon.stars"
        case .pulse: "heart"
        case .breathing: "lungs"
        case .activity: "figure.walk"
        case .nutrition: "leaf"
        case .glucose: "drop"
        case .bloodTests: "testtube.2"
        case .imaging: "viewfinder"
        case .recovery: "waveform.path.ecg"
        case .vaccinations: "syringe"
        }
    }

    var tint: Color {
        switch self {
        case .sleep, .recovery: Color(red: 0.43, green: 0.29, blue: 0.69)
        case .pulse, .bloodTests: Color(red: 0.65, green: 0.16, blue: 0.39)
        case .breathing, .imaging: Color(red: 0.18, green: 0.40, blue: 0.61)
        case .activity, .vaccinations: Color(red: 0.16, green: 0.43, blue: 0.38)
        case .nutrition: Color(red: 0.62, green: 0.42, blue: 0.12)
        case .glucose: Color(red: 0.70, green: 0.20, blue: 0.24)
        }
    }

    var resultTint: Color {
        switch self {
        case .sleep, .recovery: Color(red: 0.85, green: 0.75, blue: 1.0)
        case .pulse, .bloodTests: Color(red: 1.0, green: 0.72, blue: 0.87)
        case .breathing, .imaging: Color(red: 0.72, green: 0.83, blue: 1.0)
        case .activity, .vaccinations: Color(red: 0.68, green: 0.91, blue: 0.85)
        case .nutrition: Color(red: 1.0, green: 0.86, blue: 0.62)
        case .glucose: Color(red: 1.0, green: 0.76, blue: 0.76)
        }
    }

    /// Where the scanner marks the source on the figure: sideways from the centre line and down from the top,
    /// both as a share of the stage height, since the figure is scaled to the height of the stage.
    var anchor: (x: CGFloat, y: CGFloat) {
        switch self {
        case .sleep: (0.02, 0.055)
        case .breathing: (-0.035, 0.25)
        case .pulse: (0.03, 0.28)
        case .vaccinations: (-0.125, 0.31)
        case .bloodTests: (0.125, 0.37)
        case .recovery: (-0.13, 0.49)
        case .imaging: (0.035, 0.72)
        case .activity: (-0.04, 0.84)
        case .nutrition: (-0.015, 0.43)
        // The sensor on the left shoulder: the figure faces us, so its left is to our right.
        case .glucose: (0.105, 0.205)
        }
    }

    var labelOnLeft: Bool {
        switch self {
        case .breathing, .vaccinations, .recovery, .activity, .nutrition: true
        default: false
        }
    }

    var labelY: CGFloat {
        switch self {
        case .sleep: 0.05
        case .breathing: 0.19
        case .pulse: 0.295
        case .vaccinations: 0.34
        case .bloodTests: 0.42
        case .recovery: 0.50
        case .imaging: 0.67
        case .nutrition: 0.65
        case .glucose: 0.195
        case .activity: 0.80
        }
    }
}

private struct HealthGradeReport {
    struct Metric: Identifiable {
        let source: HealthGradeSource
        let value: String
        /// The value on the scanner's label.
        let short: String
        let context: String
        var trend: [Double] = []
        /// How many values were read, when known; otherwise the period's typical number.
        var count: Int? = nil
        var id: HealthGradeSource { source }
    }

    struct Requirement: Identifiable {
        let title: String
        let met: Bool
        var id: String { title }
    }

    let period: HealthGradePeriod
    let grade: HealthGrade
    let summary: String
    let metrics: [Metric]
    /// What it takes to reach A. Example criteria until the real ones are set.
    let requirements: [Requirement]
    /// The nutrient furthest from its recommendation in the meals, for the assistant to mention.
    var weakestNutrient: String? = nil
    /// The blood analyses outside their reference, the same as on the organ pages. A needs none.
    var bloodTestsOutside: [String] = []

    var title: String { grade.title }
    var bloodTestsWithinReference: Bool { bloodTestsOutside.isEmpty }
    var dataPoints: Int { HealthGradeSource.scanOrder.reduce(0) { $0 + count($1) } }

    func short(_ source: HealthGradeSource) -> String {
        metrics.first { $0.source == source }?.short ?? ""
    }

    func count(_ source: HealthGradeSource) -> Int {
        metrics.first { $0.source == source }?.count ?? source.dataPoints(period)
    }

    /// The example report, with the diet from the photographed meals, the glucose from the sensor and the blood
    /// analyses from the organ pages when there are enough of them.
    static func example(_ period: HealthGradePeriod, nutrition: NutritionGradeSnapshot? = nil,
                        glucose: GlucoseGradeSnapshot? = nil,
                        bloodTests: BloodTestGradeSnapshot? = nil) -> HealthGradeReport {
        let sleep: [Double], pulse: [Double], breathing: [Double], activity: [Double], recovery: [Double]
        let diet: [Double]
        let values: (sleep: String, pulse: String, breathing: String, steps: String, hrv: String)
        let summary: String
        switch period {
        case .week:
            sleep = [7.1, 6.6, 7.2, 6.8, 6.5, 7.4, 6.9]
            pulse = [59, 60, 59, 60, 59, 59, 60]
            breathing = [15.2, 15.0, 15.3, 15.1, 15.2, 15.1, 15.2]
            activity = [8100, 9400, 7800, 10200, 9100, 11800, 9600]
            recovery = [56, 58, 55, 59, 60, 58, 62]
            diet = [68, 71, 70, 74, 73, 77, 78]
            values = ("6,9", "59", "15,2", "9 430", "58")
            summary = "I exemplet har du rört dig mer under veckan. Sömn och Vp(natt) har legat jämnt."
        case .month:
            sleep = [7.2, 7.0, 7.1, 6.9, 6.8, 7.0, 6.9, 6.7, 6.9, 6.8]
            pulse = [62, 61, 61, 60, 61, 60, 59, 60, 59, 59]
            breathing = [15.1, 15.3, 15.0, 15.2, 15.1, 15.0, 15.2, 15.3, 15.1, 15.2]
            activity = [8600, 8900, 8200, 9100, 8800, 9300, 9000, 9400, 9200, 9500]
            recovery = [55, 56, 54, 57, 58, 57, 59, 60, 59, 61]
            diet = [66, 68, 67, 70, 71, 72, 74, 73, 76, 78]
            values = ("6,9", "60", "15,2", "9 000", "58")
            summary = "I exemplet har rörelsen och återhämtningen ökat under månaden. Sömnen har blivit något kortare."
        case .yearToDate:
            // One point per month so far this year; in January and February, too few months for a trend, per few days.
            let months = Calendar.current.component(.month, from: .now)
            func soFar(_ byMonth: [Double], _ byDays: [Double]) -> [Double] {
                months >= 3 ? Array(byMonth.prefix(months)) : byDays
            }
            sleep = soFar([7.3, 7.2, 7.1, 7.4, 7.0, 6.8, 6.9, 6.7, 7.0, 7.1, 6.8, 6.7], [7.2, 7.0, 7.1, 6.9, 6.8, 7.0, 6.9])
            pulse = soFar([65, 64, 63, 63, 62, 61, 60, 58, 60, 59, 58, 59], [62, 61, 61, 60, 61, 60, 59])
            breathing = soFar([15.3, 15.6, 15.4, 15.1, 15.2, 14.9, 15.1, 15.2, 15.2, 14.8, 15.0, 15.3],
                              [15.1, 15.3, 15.0, 15.2, 15.1, 15.0, 15.2])
            activity = soFar([6800, 7300, 7400, 7510, 8210, 8310, 8020, 8960, 8810, 9080, 9200, 9280],
                             [8600, 8900, 8200, 9100, 8800, 9300, 9000])
            recovery = soFar([45, 46, 49, 46, 52, 53, 49, 54, 55, 56, 58, 61], [55, 56, 54, 57, 58, 57, 59])
            diet = soFar([62, 64, 65, 66, 68, 70, 71, 72, 74, 75, 77, 78], [66, 68, 67, 70, 71, 72, 74])
            values = ("7,0", "61", "15,2", "8 240", "52")
            summary = "I exemplet har aktiviteten ökat hittills i år. Sömnen varierar mer mellan månaderna."
        }
        let dietScore = nutrition?.score ?? Int(diet.last ?? 0)
        let dietMetric = Metric(source: .nutrition, value: "\(dietScore) av 100", short: "\(dietScore)/100",
                                context: nutrition.map { "Kostbetyg · \($0.meals) måltider" } ?? "Kostbetyg i snitt",
                                trend: nutrition.map { $0.trend.count >= 2 ? $0.trend : [] } ?? diet)
        let timeInRange = glucose.map { Int(($0.timeInRange * 100).rounded()) } ?? 96
        let glucoseMetric = Metric(source: .glucose, value: "\(timeInRange) % i målområdet", short: "\(timeInRange) % i mål",
                                   context: glucose.map { "Snitt \(glucoseNumber($0.mean)) mmol/L · 14 dagar" } ?? "Tid i målområdet",
                                   trend: glucose.map { $0.trend.count >= 2 ? $0.trend : [] } ?? [94, 95, 95, 96, 97, 96, 97])
        let bloodMetric: Metric
        if let bloodTests, !bloodTests.withinReference {
            let outside = bloodTests.outside.count
            bloodMetric = Metric(source: .bloodTests, value: "\(outside) av \(bloodTests.analyses) utanför referens",
                                 short: "\(outside) utanför ref.", context: "Senaste provsvaren", count: bloodTests.analyses)
        } else if let bloodTests {
            bloodMetric = Metric(source: .bloodTests, value: "\(bloodTests.analyses) av \(bloodTests.analyses) inom referens",
                                 short: "Inom ref.", context: "Senaste provsvaren", count: bloodTests.analyses)
        } else {
            bloodMetric = Metric(source: .bloodTests, value: "4 provtagningar", short: "Inom ref.", context: "I provhistoriken")
        }
        return HealthGradeReport(
            period: period,
            grade: .b,
            summary: summary,
            metrics: [
                .init(source: .sleep, value: "\(values.sleep) tim", short: "\(values.sleep) tim",
                      context: "Per natt i snitt", trend: sleep),
                .init(source: .pulse, value: "\(values.pulse) slag/min", short: "\(values.pulse) slag/min",
                      context: "Vp(natt) i snitt", trend: pulse),
                .init(source: .breathing, value: "\(values.breathing) andetag/min", short: "\(values.breathing)/min",
                      context: "Andningsfrekvens i snitt", trend: breathing),
                .init(source: .activity, value: "\(values.steps) steg", short: "\(values.steps) steg",
                      context: "Per dag i snitt", trend: activity),
                .init(source: .recovery, value: "\(values.hrv) ms", short: "\(values.hrv) ms",
                      context: "Pulsvariation i snitt", trend: recovery),
                dietMetric,
                glucoseMetric,
                bloodMetric,
                .init(source: .imaging, value: "3 undersökningar", short: "3 svar", context: "I röntgenhistoriken"),
                .init(source: .vaccinations, value: "6 doser", short: "6 doser", context: "I vaccinationshistoriken")
            ],
            requirements: [
                .init(title: "Blodprover inom referensintervallen", met: bloodTests?.withinReference ?? true),
                .init(title: "Stabil eller sjunkande Vp(natt)", met: true),
                .init(title: "Regelbunden rörelse", met: true),
                .init(title: "Näringsrik kost, kostbetyg 70 eller mer", met: dietScore >= 70),
                .init(title: "Blodsocker i målområdet minst 70 % av tiden", met: timeInRange >= 70),
                .init(title: "Jämn sömnrytm", met: false)
            ],
            weakestNutrient: nutrition == nil ? "vitamin D" : nutrition?.weakest?.title.lowercased(),
            bloodTestsOutside: bloodTests?.outside ?? []
        )
    }
}

private func grouped(_ number: Int) -> String {
    number.formatted(.number.locale(Locale(identifier: "sv_SE")))
}

/// A steady pseudo-random number in 0..<1, the same for the same index and salt, for decorations that should not jump.
private func noise(_ index: Int, _ salt: Double) -> Double {
    let value = sin(Double(index) * 12.9898 + salt * 78.233) * 43758.5453
    return value - floor(value)
}

// MARK: - The view

/**
 Hälsobetyg: the start page shows the figure and one button. The scan reads everything; the tab bar steps aside and a
 scanner passes over the figure, marking each source on the body as it reads it. When the blood tests are read, A
 unlocks. The assistant then presents the grade full screen, and the results stay on the page afterwards, where the
 patient picks the period to look at.
 */
struct HealthGradePreview<Avatar: View, Measurements: View>: View {
    var firstName: String? = nil
    /// True while the scan and the assistant fill the screen; the tab bar hides meanwhile.
    var immersive: Binding<Bool> = .constant(false)
    /// A drawn figure, whose white background can drop out on the start page. A 3D avatar keeps its card.
    var flatFigure = true
    /// Where the finished scans are kept, per account; without a key nothing is kept (previews).
    var scanStore: UserDefaults = .standard
    var scanKey: String? = nil
    /// The test profile gets a button that starts a scan any day, to show the scan. Temporary.
    var allowsDemoScan = false
    /// The diet from the photographed meals; without it, the example's.
    var nutrition: NutritionGradeSnapshot? = nil
    /// The glucose from the sensor; without it, the example's.
    var glucose: GlucoseGradeSnapshot? = nil
    /// The blood analyses from the organ pages; without them, the example's.
    var bloodTests: BloodTestGradeSnapshot? = nil
    @ViewBuilder var avatar: () -> Avatar
    @ViewBuilder var measurements: () -> Measurements

    private enum Phase { case intro, scanning, reveal, results }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var resultFocused: Bool
    @Namespace private var scanSelection
    @State private var phase = Phase.intro
    @State private var period = HealthGradePeriod.week
    /// The kept scans, newest first, and the one the results show.
    @State private var scans: [HealthGradeScan] = []
    @State private var shownScan: HealthGradeScan.ID?
    /// The scan running now was started with the demo button.
    @State private var demoRun = false
    private let schedule = HealthGradeSchedule()
    @State private var run = 0
    /// -1 while the scanner prepares, then the index of the source being read.
    @State private var stepIndex = -1
    @State private var stepStartedAt: Date?
    @State private var scanComplete = false
    @State private var topUnlocked = false
    @State private var pending: HealthGradeReport?
    @State private var report: HealthGradeReport?
    @State private var exploredGrade: HealthGrade?
    @State private var revealCards = false
    /// 0 to 1 as the hologram builds up from its platform when the page opens.
    @State private var materialized: CGFloat = 0
    /// The title and the button arrive once the figure stands.
    @State private var introReady = false

    private let steps = HealthGradeSource.scanOrder
    private let preparation = 2.6
    private let stepDuration = 2.8
    private let ink = GradePalette.ink
    private let plum = GradePalette.plum
    private let rose = GradePalette.rose
    private let softPink = GradePalette.softPink
    private let lavender = GradePalette.lavender
    private let gold = GradePalette.gold
    private let violet = Color(red: 0.56, green: 0.34, blue: 0.82)

    var body: some View {
        ZStack {
            switch phase {
            case .intro, .scanning:
                scanner
                    .transition(.opacity)
            case .reveal:
                if let report {
                    reveal(report)
                        .transition(.opacity.combined(with: .scale(scale: 1.04)))
                }
            case .results:
                if let report {
                    resultsPage(report)
                        .transition(.opacity)
                } else {
                    noResultsPage
                        .transition(.opacity)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        // Dark text would vanish in the dark lab, where the scan now runs too, and the reveal fills the screen.
        .statusBarHidden()
        .sensoryFeedback(.selection, trigger: stepIndex) { previous, current in current > previous && current >= 0 }
        .sensoryFeedback(.success, trigger: topUnlocked) { _, unlocked in unlocked }
        .task(id: run) { await playScan() }
        .onChange(of: phase) { _, current in
            let full = current == .scanning || current == .reveal
            guard immersive.wrappedValue != full else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.88)) {
                immersive.wrappedValue = full
            }
        }
        .onDisappear { immersive.wrappedValue = false }
        .onAppear {
            if let scanKey { scans = HealthGradeScan.load(scanStore, key: scanKey) }
            materialize()
        }
    }

    // MARK: The schedule

    /// Sunday's scan, not yet made today.
    private var scanUnlocked: Bool { schedule.isUnlocked(on: .now, scans: scans) }

    private var nextUnlock: Date { schedule.nextUnlock(after: .now) }

    /// "söndag 7 december".
    private func dayTitle(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "sv_SE")))
    }

    /// What the next scan covers and when it opens.
    private var nextUnlockText: String {
        let next = nextUnlock
        let kind = schedule.isLastSundayOfMonth(next) ? "Månadens helhetsbedömning" : "Nästa scanning"
        return "\(kind) låses upp \(dayTitle(next))"
    }

    /// Said over the button on the start page.
    private var unlockStatus: (symbol: String, text: String) {
        if scanUnlocked {
            return schedule.period(on: .now) == .month
                ? ("lock.open.fill", "Månadens helhetsbedömning är upplåst")
                : ("lock.open.fill", "Veckans scanning är upplåst")
        }
        return ("lock.fill", nextUnlockText)
    }

    /// Opening the tab: the hologram builds up from its platform, then the title and the button arrive.
    private func materialize() {
        guard materialized < 1 else { return }
        guard !reduceMotion else {
            materialized = 1
            introReady = true
            return
        }
        withAnimation(.easeOut(duration: 1.6)) { materialized = 1 }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.86).delay(0.9)) { introReady = true }
    }

    // MARK: Start and scan

    /// The colour of the source being read, light enough to glow in the dark lab.
    private var currentTint: Color {
        stepIndex >= 0 && stepIndex < steps.count && !scanComplete ? steps[stepIndex].resultTint : softPink
    }

    /// The drawn figure stands as a hologram on 90 % of the stage; a 3D avatar fills its card.
    private var figureShare: CGFloat { flatFigure ? 0.9 : 1 }

    private var scanner: some View {
        let scanning = phase == .scanning
        return VStack(spacing: scanning ? 12 : 10) {
            if scanning {
                scanTopBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if scanning {
                scanPanel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                introControls
                    .opacity(introReady ? 1 : 0)
                    .offset(y: introReady ? 0 : 18)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, scanning ? 4 : 14)
        // On the start page the button stands well clear of the tab bar and the raised home button in it.
        .padding(.bottom, scanning ? 8 : 34)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .top) {
            if !scanning { introHeading }
        }
        .overlay(alignment: .topTrailing) {
            if !scanning && allowsDemoScan {
                demoButton
                    .padding(.top, 8)
                    .padding(.trailing, 16)
                    .opacity(introReady ? 1 : 0)
            }
        }
        .background { scannerBackdrop }
    }

    /// Temporary, for the test profile: starts a scan any day, as a week or a whole month, to show the scan.
    private var demoButton: some View {
        Menu {
            Button("Veckoscanning", systemImage: "calendar") { startScan(.week, demo: true) }
            Button("Månadsscanning, hela månaden", systemImage: "calendar.badge.clock") { startScan(.month, demo: true) }
        } label: {
            Label("Demo", systemImage: "play.fill")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .background {
                    Capsule()
                        .fill(Color(red: 0.13, green: 0.05, blue: 0.17).opacity(0.5))
                        .background(.ultraThinMaterial, in: Capsule())
                        .environment(\.colorScheme, .dark)
                }
                .overlay { Capsule().strokeBorder(softPink.opacity(0.5)) }
                .contentShape(Capsule())
        }
        .accessibilityLabel("Demoscanning")
        .accessibilityHint("Startar en scanning oavsett dag. Bara i testprofilen.")
    }

    /// The dark lab, for the start page and the scan alike.
    private var scannerBackdrop: some View {
        labBackdrop
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    // MARK: The start page

    /*
     The start page is a dark lab: the figure stands as a glowing hologram on a grid floor, scan lines running through
     it and light rising from its platform. No title: the tab bar already names the page, and the hologram gets the
     height. As the tab opens the hologram builds up from its platform, then the one button arrives; what the grade
     means comes after the scan. The scan runs in the same lab, on the hologram: glowing markers on the body and
     callouts that count the measurements before they settle on the average. The scan's top bar and the results still
     say the data is test data.
     */

    /// The page title for VoiceOver only; on screen the hologram stands alone.
    private var introHeading: some View {
        Text("Hälsobetyg")
            .font(.caption)
            .foregroundStyle(.clear)
            .accessibilityLabel("Hälsobetyg, testdata")
            .accessibilityAddTraits(.isHeader)
    }

    /// On Sunday, until the scan is made: start it. Every other time: open the saved results.
    private var introControls: some View {
        let status = unlockStatus
        return VStack(spacing: 12) {
            Label(status.text, systemImage: status.symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(scanUnlocked ? softPink : .white.opacity(0.72))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            if scanUnlocked {
                Button { startScan(schedule.period(on: .now)) } label: {
                    HealthPrimaryButtonLabel(title: "Starta scanning", symbol: "viewfinder", onDark: true)
                }
                .buttonStyle(HealthPressStyle())
                .accessibilityHint(schedule.period(on: .now) == .month
                                   ? "Går igenom hela månadens hälsodata och ger ett betyg från A till E."
                                   : "Går igenom veckans hälsodata och ger ett betyg från A till E.")
            } else {
                Button(action: showResults) {
                    HealthPrimaryButtonLabel(title: "Visa resultat", symbol: "chart.bar.doc.horizontal", onDark: true)
                }
                .buttonStyle(HealthPressStyle())
                .accessibilityHint("Visar resultaten från dina tidigare scanningar.")
            }
        }
    }

    /// Deep plum, a glow where the figure stands and a few faint stars.
    private var labBackdrop: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: Color(red: 0.07, green: 0.03, blue: 0.10), location: 0),
                .init(color: Color(red: 0.18, green: 0.06, blue: 0.22), location: 0.55),
                .init(color: Color(red: 0.10, green: 0.04, blue: 0.14), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [rose.opacity(0.32), .clear], center: UnitPoint(x: 0.5, y: 0.45),
                           startRadius: 0, endRadius: 360)
            RadialGradient(colors: [violet.opacity(0.22), .clear], center: .bottomLeading, startRadius: 0, endRadius: 420)
            Canvas { context, size in
                for index in 0..<70 {
                    let d = 0.8 + 1.6 * noise(index, 3)
                    var star = context
                    star.opacity = 0.15 + 0.45 * noise(index, 4)
                    star.fill(Path(ellipseIn: CGRect(x: noise(index, 1) * size.width, y: noise(index, 2) * size.height * 0.8,
                                                     width: d, height: d)), with: .color(.white))
                }
            }
        }
    }

    /// The avatar as a mask: its white background drops out and the figure stays, darker parts more opaque.
    /// One layer keeps the figure's own shading; more layers make the shape stronger.
    private func figureMask(_ figure: CGSize, layers: Int = 1) -> some View {
        ZStack {
            ForEach(0..<layers, id: \.self) { _ in
                // The faint tint around the figure is lifted out so no edge of its picture shows.
                avatar()
                    .colorInvert()
                    .brightness(-0.07)
                    .luminanceToAlpha()
            }
        }
        .frame(width: figure.width, height: figure.height)
    }

    /// The hologram: a glow, the figure in light, scan lines running through it, and the floor and platform around it.
    private func hologram(size: CGSize) -> some View {
        let figure = CGSize(width: size.width, height: size.height * 0.9)
        return ZStack(alignment: .top) {
            labLayer(size, figure: figure, front: false)
            rose.frame(width: figure.width, height: figure.height)
                .mask { figureMask(figure, layers: 2) }
                .blur(radius: 18)
                .opacity(0.9)
            LinearGradient(colors: [.white, softPink, rose, violet], startPoint: .top, endPoint: .bottom)
                .frame(width: figure.width, height: figure.height)
                .mask { figureMask(figure, layers: 2) }
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                scanLines(time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
            }
            .frame(width: figure.width, height: figure.height)
            .mask { figureMask(figure, layers: 2) }
            .blendMode(.plusLighter)
            labLayer(size, figure: figure, front: true)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        // Built from the platform up as the page opens.
        .mask(alignment: .bottom) {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: size.height * (0.04 + 0.96 * materialized) + 30)
        }
        .overlay(alignment: .top) {
            // The bright edge where the hologram is being built.
            Capsule()
                .fill(LinearGradient(colors: [.clear, softPink, .white, softPink, .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: size.width * 0.7, height: 2)
                .shadow(color: softPink, radius: 10)
                .offset(y: size.height * (1 - materialized) - 6)
                .opacity(materialized < 1 ? 1 : 0)
        }
    }

    private func scanLines(time t: Double) -> some View {
        Canvas { context, size in
            let spacing: CGFloat = 4
            let offset = CGFloat((t * 10).truncatingRemainder(dividingBy: Double(spacing)))
            var lines = Path()
            for y in stride(from: offset - spacing, through: size.height, by: spacing) {
                lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
            }
            context.fill(lines, with: .color(.white.opacity(0.24)))
        }
    }

    /// The moving parts around the hologram: the floor and platform behind it, rising light in front of it.
    private func labLayer(_ size: CGSize, figure: CGSize, front: Bool) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { gc, _ in
                let feet = CGPoint(x: size.width / 2, y: figure.height * 0.965)
                if front {
                    drawParticles(&gc, from: feet, spread: figure.height * 0.34, rise: figure.height * 0.9, time: t,
                                  color: softPink, count: 36)
                } else {
                    drawFloor(&gc, size: size, horizon: feet.y - figure.height * 0.03)
                    drawPlatform(&gc, at: feet, width: size.width, color: softPink, time: t)
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func drawPlatform(_ gc: inout GraphicsContext, at feet: CGPoint, width: CGFloat, color: Color, time t: Double) {
        func ring(_ rx: CGFloat) -> Path {
            let ry = rx * 0.17
            return Path(ellipseIn: CGRect(x: feet.x - rx, y: feet.y - ry, width: rx * 2, height: ry * 2))
        }
        let outer = width * 0.42
        gc.fill(ring(outer), with: .radialGradient(Gradient(colors: [color.opacity(0.42), color.opacity(0)]),
                                                   center: feet, startRadius: 0, endRadius: outer))
        for (index, fraction) in [0.42, 0.68, 1.0].enumerated() {
            gc.stroke(ring(outer * fraction), with: .color(color.opacity(0.77 - 0.21 * Double(index))),
                      lineWidth: index == 0 ? 1.5 : 1)
        }
        guard !reduceMotion else { return }
        let pulse = (t / 2.6).truncatingRemainder(dividingBy: 1)
        var wave = gc
        wave.opacity = (1 - pulse) * 0.7
        wave.stroke(ring(outer * (0.3 + 0.8 * pulse)), with: .color(color), lineWidth: 1.2)
    }

    /// Light points rising from the platform.
    private func drawParticles(_ gc: inout GraphicsContext, from feet: CGPoint, spread: CGFloat, rise: CGFloat,
                               time t: Double, color: Color, count: Int) {
        guard !reduceMotion else { return }
        for index in 0..<count {
            let progress = (t * (0.05 + 0.07 * noise(index, 2)) + noise(index, 3)).truncatingRemainder(dividingBy: 1)
            let x = feet.x + (noise(index, 1) - 0.5) * spread * (1 - 0.35 * progress)
            let y = feet.y - progress * rise
            let d = 1.4 + 2.2 * noise(index, 4)
            var point = gc
            point.opacity = sin(.pi * progress) * (0.35 + 0.55 * noise(index, 5))
            point.fill(Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)), with: .color(color))
        }
    }

    /// A grid floor in perspective under the hologram, brightest at its feet.
    private func drawFloor(_ gc: inout GraphicsContext, size: CGSize, horizon: CGFloat) {
        let bottom = size.height, middle = size.width / 2
        guard bottom > horizon + 4 else { return }
        let vanish = horizon - 70
        var lines = Path()
        for index in -9...9 {
            let end = CGPoint(x: middle + CGFloat(index) * size.width / 7, y: bottom)
            let share = (horizon - vanish) / (bottom - vanish)
            lines.move(to: CGPoint(x: middle + (end.x - middle) * share, y: horizon))
            lines.addLine(to: end)
        }
        for index in 0..<6 {
            let y = horizon + (bottom - horizon) * pow(CGFloat(index) / 5, 1.7)
            lines.move(to: CGPoint(x: 0, y: y))
            lines.addLine(to: CGPoint(x: size.width, y: y))
        }
        gc.stroke(lines, with: .radialGradient(Gradient(colors: [softPink.opacity(0.5), softPink.opacity(0)]),
                                               center: CGPoint(x: middle, y: horizon + 10), startRadius: 0,
                                               endRadius: size.width * 0.55),
                  lineWidth: 0.8)
    }

    private var scanTopBar: some View {
        HStack {
            Button(action: cancelScan) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.10), in: Circle())
                    .overlay { Circle().strokeBorder(.white.opacity(0.18)) }
            }
            .buttonStyle(HealthPressStyle())
            .accessibilityLabel("Avbryt scanningen")
            .frame(width: 96, alignment: .leading)

            Spacer(minLength: 4)
            VStack(spacing: 1) {
                Text(scanComplete ? "Scanning klar" : "Skannar")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
                Text("All hälsodata · Testdata")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 4)

            Button("Hoppa över", action: finishScan)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(softPink)
                .frame(width: 96, alignment: .trailing)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
        }
    }

    private var stage: some View {
        let shape = RoundedRectangle(cornerRadius: 32)
        // The drawn figure stays a hologram through the scan; a 3D avatar keeps its own card.
        let card = !flatFigure
        return GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                if card {
                    avatar()
                        .frame(width: size.width, height: size.height)
                        .background(.white.opacity(0.06))
                        .overlay { if phase == .scanning { scanGuides(currentTint) } }
                        .transition(.opacity)
                } else {
                    hologram(size: size)
                        .overlay {
                            if phase == .scanning {
                                scanGuides(currentTint)
                                    .transition(.opacity)
                            }
                        }
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .overlay {
                if !reduceMotion && !scanComplete {
                    TimelineView(.animation) { context in
                        beam(size: size, now: context.date)
                    }
                    .transaction { $0.animation = nil }
                }
            }
            .overlay {
                if scanComplete {
                    RadialGradient(colors: [rose.opacity(0.14), .clear],
                                   center: .center, startRadius: 0, endRadius: size.height * 0.58)
                        .transition(.opacity)
                }
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(currentTint.opacity(phase == .scanning ? 0.28 : card ? 0.18 : 0)) }
        // The markers and callouts lie over the frame, so the rounded corners never cut a callout.
        .overlay {
            if phase == .scanning {
                GeometryReader { proxy in
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                        hud(size: proxy.size, now: context.date)
                    }
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func smooth(_ value: Double) -> Double { value * value * (3 - 2 * value) }

    /// 0...1 through the current step (or the preparation).
    private func stepProgress(_ now: Date) -> Double {
        if scanComplete || reduceMotion { return 1 }
        let duration = stepIndex < 0 ? preparation : stepDuration
        return min(1, max(0, now.timeIntervalSince(stepStartedAt ?? now) / duration))
    }

    private func beam(size: CGSize, now: Date) -> some View {
        let position: Double
        let upward: Bool
        if phase == .intro {
            // Idle: a slow pass up and down.
            let cycle = now.timeIntervalSinceReferenceDate / 3.8
            let fraction = cycle - floor(cycle)
            upward = Int(floor(cycle)).isMultiple(of: 2) == false
            position = upward ? 1 - smooth(fraction) : smooth(fraction)
        } else {
            let duration = stepIndex < 0 ? preparation : stepDuration
            let elapsed = now.timeIntervalSince(stepStartedAt ?? now)
            let progress = min(1, max(0, elapsed / (duration - 0.18)))
            upward = !(stepIndex + 1).isMultiple(of: 2)
            position = upward ? 1 - smooth(progress) : smooth(progress)
        }
        return scanBeam(tint: currentTint, upward: upward)
            .frame(width: size.width, height: 122)
            .position(x: size.width / 2, y: 16 + (size.height - 32) * position)
            .opacity(phase == .intro ? 0.7 : 1)
    }

    private func scanGuides(_ tint: Color) -> some View {
        Canvas { context, size in
            let inset: CGFloat = 17
            let length: CGFloat = 17
            var brackets = Path()
            for x in [inset, size.width - inset] {
                for y in [inset, size.height - inset] {
                    let dx = x == inset ? length : -length
                    let dy = y == inset ? length : -length
                    brackets.move(to: CGPoint(x: x, y: y + dy))
                    brackets.addLine(to: CGPoint(x: x, y: y))
                    brackets.addLine(to: CGPoint(x: x + dx, y: y))
                }
            }
            context.stroke(brackets, with: .color(tint.opacity(0.54)),
                           style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))

            var ruler = Path()
            for tick in 1..<24 {
                let y = inset + (size.height - inset * 2) * CGFloat(tick) / 24
                let width: CGFloat = tick.isMultiple(of: 4) ? 7 : 3
                ruler.move(to: CGPoint(x: inset, y: y))
                ruler.addLine(to: CGPoint(x: inset + width, y: y))
                ruler.move(to: CGPoint(x: size.width - inset - width, y: y))
                ruler.addLine(to: CGPoint(x: size.width - inset, y: y))
            }
            context.stroke(ruler, with: .color(tint.opacity(0.25)), lineWidth: 1)
        }
    }

    private func scanBeam(tint: Color, upward: Bool) -> some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0.02),
            .init(color: tint.opacity(0.07), location: 0.28),
            .init(color: tint.opacity(0.30), location: 0.49),
            .init(color: rose.opacity(0.26), location: 0.52),
            .init(color: .clear, location: 0.75)
        ], startPoint: upward ? .bottom : .top, endPoint: upward ? .top : .bottom)
            .overlay {
                Rectangle()
                    .fill(LinearGradient(colors: [.clear, tint, rose, tint, .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 2)
                    .shadow(color: tint.opacity(0.85), radius: 9)
                    .overlay {
                        Rectangle()
                            .fill(LinearGradient(colors: [.clear, softPink, .clear],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(height: 1)
                    }
            }
            .overlay {
                HStack {
                    Circle().fill(tint).frame(width: 6, height: 6)
                    Spacer()
                    Circle().fill(tint).frame(width: 6, height: 6)
                }
                .padding(.horizontal, 14)
                .shadow(color: tint.opacity(0.85), radius: 6)
            }
    }

    // MARK: Markers on the body

    private let labelWidth: CGFloat = 98
    private let labelInset: CGFloat = 10
    /// How far a callout's centre keeps from the top and bottom of the stage: half its height and a margin,
    /// so a callout high on the body (sleep, at the head) stays whole inside the frame on smaller phones too.
    private let labelClearance: CGFloat = 50
    /// The share of a step during which its callout counts the measurements, before it settles on the average.
    private let countingShare = 0.72

    private func anchorPoint(_ source: HealthGradeSource, in size: CGSize) -> CGPoint {
        let figure = size.height * figureShare
        return CGPoint(x: size.width / 2 + source.anchor.x * figure, y: source.anchor.y * figure)
    }

    private func labelCenter(_ source: HealthGradeSource, in size: CGSize) -> CGPoint {
        let x = source.labelOnLeft ? labelInset + labelWidth / 2 : size.width - labelInset - labelWidth / 2
        let y = source.labelY * size.height * figureShare
        return CGPoint(x: x, y: min(max(y, labelClearance), size.height - labelClearance))
    }

    /// 0 hidden, 1 fully shown: a marker appears as its source is read and stays.
    private func visibility(_ index: Int, progress: Double) -> Double {
        if scanComplete || index < stepIndex { return 1 }
        if index == stepIndex { return reduceMotion ? 1 : min(1, progress / 0.12) }
        return 0
    }

    private func hud(size: CGSize, now: Date) -> some View {
        let progress = stepProgress(now)
        let active = scanComplete ? -1 : stepIndex
        let ping = now.timeIntervalSinceReferenceDate * 0.9
        let pingPhase = ping - floor(ping)
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for (index, source) in steps.enumerated() {
                    let shown = visibility(index, progress: progress)
                    guard shown > 0 else { continue }
                    let anchor = anchorPoint(source, in: size)
                    let center = labelCenter(source, in: size)
                    let edge = CGPoint(x: center.x + (source.labelOnLeft ? labelWidth / 2 : -labelWidth / 2), y: center.y)
                    var layer = context
                    layer.opacity = shown
                    let glow = source.resultTint
                    var line = Path()
                    line.move(to: edge)
                    line.addLine(to: CGPoint(x: edge.x + (source.labelOnLeft ? 10 : -10), y: edge.y))
                    line.addLine(to: anchor)
                    layer.stroke(line, with: .color(glow.opacity(0.7)),
                                 style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [3, 3]))
                    // A soft halo, then the marker itself, so it glows on the hologram.
                    layer.fill(Path(ellipseIn: CGRect(x: anchor.x - 11, y: anchor.y - 11, width: 22, height: 22)),
                               with: .radialGradient(Gradient(colors: [glow.opacity(0.55), glow.opacity(0)]),
                                                     center: anchor, startRadius: 0, endRadius: 11))
                    layer.fill(Path(ellipseIn: CGRect(x: anchor.x - 3.5, y: anchor.y - 3.5, width: 7, height: 7)),
                               with: .color(.white))
                    layer.stroke(Path(ellipseIn: CGRect(x: anchor.x - 7, y: anchor.y - 7, width: 14, height: 14)),
                                 with: .color(glow.opacity(0.6)), lineWidth: 1)
                    if index == active && !reduceMotion {
                        let radius = 7 + 18 * pingPhase
                        var pingLayer = context
                        pingLayer.opacity = 1 - pingPhase
                        pingLayer.stroke(Path(ellipseIn: CGRect(x: anchor.x - radius, y: anchor.y - radius,
                                                                width: radius * 2, height: radius * 2)),
                                         with: .color(glow), lineWidth: 1.5)
                    }
                }
            }
            ForEach(Array(steps.enumerated()), id: \.element) { index, source in
                let shown = visibility(index, progress: progress)
                if shown > 0 {
                    hudLabel(source, counting: index == active && progress < countingShare ? progress / countingShare : nil)
                        .scaleEffect(0.85 + 0.15 * shown, anchor: source.labelOnLeft ? .leading : .trailing)
                        .opacity(shown)
                        .position(labelCenter(source, in: size))
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// A callout on the body. While its source is read it counts the measurements up (`counting` runs 0 to 1);
    /// then it settles on the average, with the number of measurements under it.
    private func hudLabel(_ source: HealthGradeSource, counting: Double?) -> some View {
        let alignment: HorizontalAlignment = source.labelOnLeft ? .leading : .trailing
        let shape = RoundedRectangle(cornerRadius: 12)
        let glow = source.resultTint
        let total = pending?.count(source) ?? source.dataPoints(period)
        let golden = source == .bloodTests && topUnlocked
        let value: String
        let caption: String
        if let counting {
            value = grouped(Int((Double(total) * counting).rounded()))
            caption = source.unit
        } else {
            value = pending?.short(source) ?? ""
            caption = source.settledCaption(total)
        }
        return VStack(alignment: alignment, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: counting == nil ? "checkmark.circle.fill" : source.symbol)
                    .font(.system(size: 9, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                Text(source.hudTitle.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(golden ? GradePalette.gold : glow)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(caption)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let counting {
                Capsule()
                    .fill(.white.opacity(0.12))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule().fill(glow).frame(width: proxy.size.width * counting)
                        }
                    }
                    .frame(height: 2)
                    .padding(.top, 3)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(width: labelWidth, alignment: source.labelOnLeft ? .leading : .trailing)
        .background {
            shape.fill(Color(red: 0.13, green: 0.05, blue: 0.17).opacity(0.72))
                .background(.ultraThinMaterial, in: shape)
                .environment(\.colorScheme, .dark)
        }
        .overlay { shape.strokeBorder(golden ? GradePalette.gold : glow.opacity(0.45), lineWidth: golden ? 1.5 : 1) }
        .shadow(color: (golden ? GradePalette.gold : glow).opacity(0.35), radius: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(source.title): \(counting == nil ? "\(value), \(caption)" : "räknar \(value) \(caption)")")
    }

    // MARK: The scan panel

    private var scanPanel: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let progress = stepProgress(context.date)
            // Only what is read now and how far the scan has come, so the hologram keeps the height.
            VStack(alignment: .leading, spacing: 14) {
                currentStep(progress: progress)
                segments(progress: progress)
            }
        }
        .padding(16)
        .background {
            // Dark glass, so the lab and the hologram carry on behind it.
            RoundedRectangle(cornerRadius: 26)
                .fill(Color(red: 0.13, green: 0.05, blue: 0.17).opacity(0.55))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
                .environment(\.colorScheme, .dark)
        }
        .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.14)) }
        .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
        .accessibilityElement(children: .combine)
    }

    private func currentStep(progress: Double) -> some View {
        let preparing = stepIndex < 0
        let source = preparing || scanComplete ? nil : steps[stepIndex]
        let title = scanComplete ? "Räknar fram ditt betyg" : source?.title ?? "Förbereder scanningen"
        // The measurements are counted in the callouts on the body; the panel tells what is read and why.
        let detail = scanComplete
            ? "Väger samman \(grouped(pending?.dataPoints ?? 0)) datapunkter från \(steps.count) källor till ett betyg från A till E."
            : source?.measures ?? "Hämtar din hälsodata från Apple Hälsa och din journal."
        let symbol = scanComplete ? "checkmark" : source?.symbol ?? "sparkles"

        return HStack(spacing: 14) {
            ZStack {
                Circle().fill(currentTint.opacity(0.10))
                Circle().stroke(currentTint.opacity(0.15), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(AngularGradient(colors: [currentTint, rose, currentTint], center: .center),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(currentTint)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer(minLength: 6)
                    if !preparing {
                        Text("\(scanComplete ? steps.count : stepIndex + 1)/\(steps.count)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white.opacity(0.55))
                            .monospacedDigit()
                    }
                }
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2, reservesSpace: true)
            }
        }
    }

    private func segments(progress: Double) -> some View {
        HStack(spacing: 4) {
            ForEach(steps.indices, id: \.self) { index in
                let fill = scanComplete || index < stepIndex ? 1 : index == stepIndex ? progress : 0
                Capsule()
                    .fill(.white.opacity(0.10))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(LinearGradient(colors: [steps[index].resultTint, softPink], startPoint: .leading, endPoint: .trailing))
                                .frame(width: proxy.size.width * fill)
                        }
                    }
                    .frame(height: 5)
                    .clipShape(Capsule())
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: The assistant

    private func reveal(_ report: HealthGradeReport) -> some View {
        HealthGradeReveal(firstName: firstName, grade: report.grade.rawValue, gradeTitle: report.title,
                          gradePosition: report.grade.position, positiveGrade: report.grade == .a || report.grade == .b,
                          findings: report.revealFindings, isExample: true,
                          periodTitle: report.period.title, periodSpan: report.period.recent,
                          trendStart: report.period.trendStart,
                          sources: steps.map(\.symbol), dataPoints: report.dataPoints) {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { phase = .results }
        }
    }

    // MARK: Results

    private func resultsPage(_ report: HealthGradeReport) -> some View {
        ScrollView {
            results(report)
                .frame(maxWidth: 560)
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.top)
        .background { resultsBackdrop }
    }

    private func results(_ report: HealthGradeReport) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("Hälsobetyg")
                    .font(.largeTitle.bold())
                    .tracking(-0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                testBadge
            }

            if scans.count > 0 {
                scanHistory
            }
            gradeCard(report)
            if !report.grade.isTop {
                topTierCard(report)
            }
            gradeGuide(assigned: report.grade)

            VStack(alignment: .leading, spacing: 4) {
                Text("Resultat")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Exempeltrender \(report.period.recent)")
                    .font(.footnote)
                    .foregroundStyle(lavender)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                     count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                ForEach(Array(report.metrics.enumerated()), id: \.element.id) { index, metric in
                    metricCard(metric, period: report.period)
                        .opacity(revealCards || reduceMotion ? 1 : 0)
                        .offset(y: revealCards || reduceMotion ? 0 : 10)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.35).delay(Double(index) * 0.065),
                                   value: revealCards)
                }
            }

            NavigationLink {
                measurements()
                    .navigationTitle("Mina hälsodata")
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                Label("Visa mina mätningar", systemImage: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(ink)
                    .background(softPink, in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { phase = .reveal }
            } label: {
                Label("Låt assistenten berätta igen", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            nextScanFooter
        }
        .foregroundStyle(.white)
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            revealCards = true
            resultFocused = true
        }
    }

    /// The kept scans, newest first: each Sunday's week, and each month's overall assessment.
    private var scanHistory: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(scans) { scan in
                    let selected = scan.id == shownScan
                    Button { show(scan) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(scan.title)
                                    .font(.subheadline.weight(.bold))
                                Text(scan.grade)
                                    .font(.system(.caption, design: .rounded).weight(.heavy))
                                    .padding(.horizontal, 5)
                                    .background((selected ? ink : .white).opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                            }
                            Text(scan.subtitle)
                                .font(.caption2.weight(.semibold))
                                .opacity(0.75)
                        }
                        .foregroundStyle(selected ? ink : .white)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 14)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(softPink)
                                    .matchedGeometryEffect(id: "scan", in: scanSelection)
                                    .shadow(color: softPink.opacity(0.35), radius: 8, y: 3)
                            } else {
                                Capsule().fill(.white.opacity(0.08))
                            }
                        }
                        .overlay { Capsule().strokeBorder(.white.opacity(selected ? 0 : 0.15)) }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tidigare scanningar")
    }

    /// Under the results: start Sunday's scan here if it is open, else when the next one unlocks.
    @ViewBuilder
    private var nextScanFooter: some View {
        if scanUnlocked {
            Button { startScan(schedule.period(on: .now)) } label: {
                Label(schedule.period(on: .now) == .month ? "Starta månadens scanning" : "Starta veckans scanning",
                      systemImage: "viewfinder")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Label(nextUnlockText, systemImage: "lock.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    /// "Visa resultat" before the first scan: what to expect, and when.
    private var noResultsPage: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(softPink)
                .accessibilityHidden(true)
            Text("Inga resultat än")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Hälsobetyget scannas på söndagar och täcker veckan. Sista söndagen i månaden blir det en helhetsbedömning av hela månaden.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.78))
                .multilineTextAlignment(.center)
            Label(nextUnlockText, systemImage: "lock.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(softPink)
            Spacer()
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { phase = .intro }
            } label: {
                Text("Tillbaka")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { resultsBackdrop }
    }

    private var resultsBackdrop: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: Color(red: 0.17, green: 0.08, blue: 0.22), location: 0),
                .init(color: Color(red: 0.32, green: 0.13, blue: 0.37), location: 0.51),
                .init(color: Color(red: 0.25, green: 0.10, blue: 0.32), location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)

            RadialGradient(colors: [rose.opacity(0.56), .clear],
                           center: UnitPoint(x: 0.96, y: 0.15), startRadius: 0, endRadius: 360)
            RadialGradient(colors: [Color(red: 0.56, green: 0.34, blue: 0.82).opacity(0.28), .clear],
                           center: .bottomLeading, startRadius: 0, endRadius: 410)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func gradeCard(_ report: HealthGradeReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    gradeSeal(report.grade)
                    gradeSummary(report.title)
                        .fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 12) {
                    gradeSeal(report.grade)
                    gradeSummary(report.title)
                }
            }

            Text(report.summary)
                .font(.subheadline)
                .foregroundStyle(lavender)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 26)
            shape.fill(LinearGradient(colors: [.white.opacity(0.13), rose.opacity(0.14)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { shape.strokeBorder(.white.opacity(0.19)) }
        }
    }

    private func gradeSeal(_ grade: HealthGrade) -> some View {
        let ring: [Color] = grade.isTop ? [GradePalette.goldLight, gold, GradePalette.goldDeep, GradePalette.goldLight]
                                        : [.white, lavender, softPink, .white]
        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [softPink.opacity(0.25), softPink.opacity(0.05)],
                                     center: .topLeading, startRadius: 0, endRadius: 145))
                .padding(9)
            Circle().strokeBorder(.white.opacity(0.18), lineWidth: 5)
            Circle()
                .trim(from: 0, to: revealCards || reduceMotion ? grade.position : 0)
                .stroke(AngularGradient(colors: ring, center: .center),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(2.5)
                .shadow(color: (grade.isTop ? gold : softPink).opacity(0.48), radius: 8)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.75), value: revealCards)
            Text(grade.rawValue)
                .font(.system(size: 58, weight: .bold, design: .rounded))
                .foregroundStyle(grade.isTop ? AnyShapeStyle(GradePalette.goldGradient) : AnyShapeStyle(.white))
        }
        .frame(width: 104, height: 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exempelbetyg \(grade.rawValue) på skalan A till E")
        .accessibilityFocused($resultFocused)
    }

    private func gradeSummary(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Ditt betyg")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(lavender)
            Text(title).font(.title2.bold())
        }
    }

    private func topTierCard(_ report: HealthGradeReport) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("A")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                    .frame(width: 44, height: 44)
                    .background(GradePalette.goldGradient, in: RoundedRectangle(cornerRadius: 13))
                    .shadow(color: gold.opacity(0.5), radius: 10, y: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vägen till A")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: "Topp 10 % av GoHealths användare")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(gold)
                }
            }
            ForEach(report.requirements) { item in
                HStack(spacing: 10) {
                    Image(systemName: item.met ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(item.met ? Color(red: 0.5, green: 0.96, blue: 0.8) : lavender.opacity(0.7))
                    Text(item.title)
                        .font(.subheadline)
                    Spacer(minLength: 4)
                    Text(item.met ? "Klart" : "Kvar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(item.met ? lavender : gold)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Exempel på kriterier. A kräver alltid blodprover med bra resultat.")
                .font(.caption)
                .foregroundStyle(lavender.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape.fill(LinearGradient(colors: [gold.opacity(0.16), .white.opacity(0.04)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { shape.strokeBorder(gold.opacity(0.35)) }
        }
    }

    private func gradeGuide(assigned: HealthGrade) -> some View {
        let selection = exploredGrade ?? assigned

        return VStack(alignment: .leading, spacing: 12) {
            Text("Betygsskalan")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Välj ett betyg för att se exempel.")
                .font(.footnote)
                .foregroundStyle(lavender)

            HStack(spacing: 7) {
                ForEach(HealthGrade.allCases, id: \.self) { grade in
                    gradeButton(grade, assigned: grade == assigned, selected: grade == selection)
                }
            }

            Rectangle()
                .fill(.white.opacity(0.16))
                .frame(height: 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 11) {
                Text("Exempel för betyg \(selection.rawValue)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(selection.isTop ? gold : softPink)
                Text(selection.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(selection.examples) { example in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "circle.fill")
                            .font(.system(size: 5))
                            .foregroundStyle(lavender)
                            .padding(.top, 6)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(example.title)
                                .font(.subheadline.weight(.semibold))
                            Text(example.detail)
                                .font(.footnote)
                                .foregroundStyle(lavender)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .id(selection)
            .transition(.opacity)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(resultSurface(cornerRadius: 24))
    }

    private func gradeButton(_ grade: HealthGrade, assigned: Bool, selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13)
        let border: Color = grade.isTop ? gold.opacity(selected ? 1 : 0.6)
            : selected && !assigned ? lavender : .white.opacity(0.19)

        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                exploredGrade = grade
            }
        } label: {
            HStack(spacing: 3) {
                Text(grade.rawValue)
                    .font(.headline)
                if assigned {
                    Image(systemName: "checkmark")
                        .font(.caption2.bold())
                        .accessibilityHidden(true)
                } else if grade.isTop {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 9, weight: .bold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(assigned ? ink : grade.isTop ? gold : .white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(assigned ? softPink : .white.opacity(selected ? 0.13 : 0.06), in: shape)
            .overlay { shape.strokeBorder(border, lineWidth: selected && !assigned ? 1.5 : 1) }
            .shadow(color: assigned ? softPink.opacity(0.28) : .clear, radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Betyg \(grade.rawValue)")
        .accessibilityValue(assigned ? "Ditt betyg" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Visar exempel för det här betyget")
    }

    private func resultSurface(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return shape.fill(.white.opacity(0.07))
            .overlay { shape.strokeBorder(.white.opacity(0.15)) }
    }

    private var testBadge: some View {
        Text("Testdata")
            .font(.caption.weight(.bold))
            .foregroundStyle(plum)
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .background(Color(red: 0.98, green: 0.89, blue: 0.94), in: Capsule())
    }

    private func metricCard(_ metric: HealthGradeReport.Metric, period: HealthGradePeriod) -> some View {
        let accent = metric.source.resultTint

        return VStack(alignment: .leading, spacing: 7) {
            Image(systemName: metric.source.symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(accent)
                .frame(width: 37, height: 37)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(metric.source.title)
                .font(.subheadline.weight(.semibold))
            Text(metric.value)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text(metric.context)
                .font(.caption)
                .foregroundStyle(lavender)
            if let low = metric.trend.min(), let high = metric.trend.max() {
                let margin = max((high - low) * 0.24, 0.1)
                Chart(Array(metric.trend.enumerated()), id: \.offset) { index, value in
                    LineMark(x: .value("Tid", index), y: .value("Värde", value))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .foregroundStyle(accent)
                    AreaMark(x: .value("Tid", index), yStart: .value("Bas", low - margin),
                             yEnd: .value("Värde", value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [accent.opacity(0.25), .clear],
                                                        startPoint: .top, endPoint: .bottom))
                }
                .chartYScale(domain: (low - margin)...(high + margin))
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 29)
                .accessibilityLabel("Utveckling \(period.recent) med testdata")
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(resultSurface(cornerRadius: 19))
    }

    // MARK: Flow

    /// The period comes from the day (or the demo menu); the patient only presses the button.
    private func startScan(_ scanPeriod: HealthGradePeriod, demo: Bool = false) {
        period = scanPeriod
        demoRun = demo
        revealCards = false
        exploredGrade = nil
        pending = .example(scanPeriod, nutrition: nutrition, glucose: glucose, bloodTests: bloodTests)
        report = nil
        stepIndex = -1
        stepStartedAt = .now
        scanComplete = false
        topUnlocked = false
        withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.88)) { phase = .scanning }
        run += 1
    }

    private func cancelScan() {
        run += 1
        withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.88)) {
            phase = .intro
            stepIndex = -1
            scanComplete = false
            topUnlocked = false
        }
    }

    /// "Visa resultat": the latest kept scan, or what to expect before the first one.
    private func showResults() {
        if let latest = scans.first {
            show(latest, animated: false)
        } else {
            report = nil
        }
        revealCards = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { phase = .results }
    }

    private func show(_ scan: HealthGradeScan, animated: Bool = true) {
        guard scan.id != shownScan || report == nil else { return }
        withAnimation(animated && !reduceMotion ? .spring(response: 0.35, dampingFraction: 0.85) : nil) {
            shownScan = scan.id
            period = scan.period
            exploredGrade = nil
            report = .example(scan.period, nutrition: nutrition, glucose: glucose, bloodTests: bloodTests)
        }
    }

    /// Kept on this iPhone until the account is deleted; a real scan uses up today's Sunday.
    private func keep(_ finished: HealthGradeReport) {
        let scan = HealthGradeScan(date: .now, period: finished.period, grade: finished.grade.rawValue, isDemo: demoRun)
        scans.insert(scan, at: 0)
        shownScan = scan.id
        if let scanKey { HealthGradeScan.save(scans, scanStore, key: scanKey) }
    }

    private func playScan() async {
        guard phase == .scanning, report == nil else { return }
        do {
            stepStartedAt = .now
            try await Task.sleep(for: .seconds(preparation))
            for index in steps.indices {
                try Task.checkCancellation()
                guard phase == .scanning else { return }
                stepStartedAt = .now
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { stepIndex = index }
                if steps[index] == .bloodTests, pending?.bloodTestsWithinReference ?? true {
                    try await Task.sleep(for: .seconds(stepDuration * 0.75))
                    try Task.checkCancellation()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.6)) { topUnlocked = true }
                    // Let the unlocked A sink in.
                    try await Task.sleep(for: .seconds(stepDuration * 0.25 + 1.0))
                } else {
                    try await Task.sleep(for: .seconds(stepDuration))
                }
            }
            try Task.checkCancellation()
            guard phase == .scanning else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { scanComplete = true }
            try await Task.sleep(for: .seconds(1.8))
            try Task.checkCancellation()
            finishScan()
        } catch {
            // Cancelled: the scan was skipped, stopped or the tab was left.
        }
    }

    private func finishScan() {
        guard phase == .scanning else { return }
        let finished = pending ?? .example(period, nutrition: nutrition, glucose: glucose, bloodTests: bloodTests)
        report = finished
        keep(finished)
        topUnlocked = finished.bloodTestsWithinReference
        run += 1
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { phase = .reveal }
    }
}

// MARK: - Findings for the assistant

private extension HealthGradeReport {
    /// A blood analysis inside a sentence: "Totalkolesterol" becomes "totalkolesterol", "TSH" stays.
    static func inSentence(_ name: String) -> String {
        let letters = Array(name)
        guard letters.count > 1, letters[1].isLowercase else { return name }
        return name.prefix(1).lowercased() + name.dropFirst()
    }

    /// What the assistant tells: each trend compared between the start and the end of the period, good news first.
    var revealFindings: [HealthRevealFinding] {
        func mean(_ values: ArraySlice<Double>) -> Double { values.reduce(0, +) / Double(max(values.count, 1)) }
        let start = period.start, over = period.over
        var found: [HealthRevealFinding] = []
        for metric in metrics where metric.trend.count >= 6 {
            let first = mean(metric.trend.prefix(3)), last = mean(metric.trend.suffix(3))
            let percent = first == 0 ? 0 : Int(((last - first) / first * 100).rounded())
            let source = metric.source
            func make(_ title: String, _ speech: String, _ tone: HealthRevealFinding.Tone) -> HealthRevealFinding {
                HealthRevealFinding(id: "\(source)", symbol: source.symbol, title: title, speech: speech, value: metric.value,
                                    context: metric.context, change: percent, trend: metric.trend, tone: tone,
                                    tint: source.resultTint)
            }
            switch source {
            case .activity:
                if percent >= 5 {
                    found.append(make("Du rör dig mer", "Du rör dig mer! Du tar \(percent) procent fler steg per dag än \(start).", .good))
                } else if percent <= -5 {
                    found.append(make("Mindre rörelse", "Du tar \(abs(percent)) procent färre steg per dag än \(start).", .watch))
                } else {
                    found.append(make("Jämn aktivitet", "Din aktivitet har varit jämn \(over).", .steady))
                }
            case .pulse:
                let beats = Int((last - first).rounded())
                if beats <= -2 {
                    found.append(make("Lugnare hjärta", "Din vilopuls på natten har sjunkit med \(abs(beats)) slag per minut \(over). Det brukar hänga ihop med bättre kondition.", .good))
                } else if beats >= 2 {
                    found.append(make("Vp(natt) har stigit", "Din vilopuls på natten ligger \(beats) slag per minut högre än \(start).", .watch))
                } else {
                    found.append(make("Stabil Vp(natt)", "Din vilopuls på natten är stabil \(over).", .steady))
                }
            case .recovery:
                if percent >= 5 {
                    found.append(make("Bättre återhämtning", "Din pulsvariation har ökat med \(percent) procent. Det tyder på bra återhämtning.", .good))
                } else if percent <= -5 {
                    found.append(make("Sämre återhämtning", "Din pulsvariation har minskat med \(abs(percent)) procent.", .watch))
                } else {
                    found.append(make("Jämn återhämtning", "Din pulsvariation är jämn \(over).", .steady))
                }
            case .sleep:
                let minutes = Int(((last - first) * 60).rounded())
                if minutes <= -15 {
                    found.append(make("Sömnen har blivit kortare", "Du sover i snitt \(abs(minutes)) minuter mindre per natt än \(start). Det är värt att hålla koll på.", .watch))
                } else if minutes >= 15 {
                    found.append(make("Du sover längre", "Du sover i snitt \(minutes) minuter längre per natt än \(start).", .good))
                } else {
                    found.append(make("Jämn sömn", "Din sömn är jämn \(over).", .steady))
                }
            case .nutrition:
                let points = Int((last - first).rounded())
                let missing = weakestNutrient.map { " Det som oftast saknas i dina måltider är \($0)." } ?? ""
                if points >= 3 {
                    found.append(make("Bättre kost", "Ditt kostbetyg har gått upp med \(points) poäng \(over), till \(metric.value).\(missing)", .good))
                } else if points <= -3 {
                    found.append(make("Kosten har blivit sämre", "Ditt kostbetyg har gått ner med \(abs(points)) poäng \(over).\(missing)", .watch))
                } else {
                    found.append(make("Jämn kost", "Ditt kostbetyg har legat jämnt, runt \(metric.value).\(missing)", .steady))
                }
            case .glucose:
                let points = Int((last - first).rounded())
                if points >= 3 {
                    found.append(make("Jämnare blodsocker", "Ditt blodsocker ligger i målområdet mer av tiden än \(start), nu \(metric.value).", .good))
                } else if points <= -3 {
                    found.append(make("Blodsockret varierar mer", "Ditt blodsocker ligger i målområdet \(abs(points)) procentenheter mindre av tiden än \(start). Titta på vilka måltider som ger störst svar.", .watch))
                } else {
                    found.append(make("Jämnt blodsocker", "Ditt blodsocker har legat jämnt, \(metric.value).", .steady))
                }
            case .breathing:
                if abs(percent) < 5 {
                    found.append(make("Stabil andning", "Din andningsfrekvens är stabil, runt \(metric.value).", .steady))
                } else {
                    found.append(make("Andningen har ändrats", "Din andningsfrekvens har ändrats med \(percent) procent \(over).", .watch))
                }
            default:
                break
            }
        }
        if let blood = metrics.first(where: { $0.source == .bloodTests }), bloodTestsWithinReference {
            found.append(HealthRevealFinding(id: "bloodTests", symbol: HealthGradeSource.bloodTests.symbol,
                                             title: "Blodproverna är inom referens",
                                             speech: "Dina blodprover ligger inom referensintervallen. Det är ett krav för att kunna få betyg A.",
                                             value: blood.value, context: blood.context, change: nil, trend: [], tone: .good,
                                             tint: HealthGradeSource.bloodTests.resultTint))
        } else if let blood = metrics.first(where: { $0.source == .bloodTests }) {
            let count = bloodTestsOutside.count
            let names = bloodTestsOutside.map(Self.inSentence)
            let list = names.count > 1 ? names.dropLast().joined(separator: ", ") + " och " + (names.last ?? "") : names.joined()
            let word = ["Ett", "Två", "Tre", "Fyra", "Fem", "Sex"].indices.contains(count - 1)
                ? ["Ett", "Två", "Tre", "Fyra", "Fem", "Sex"][count - 1] : "\(count)"
            let interval = count == 1 ? "referensintervallet" : "referensintervallen"
            found.append(HealthRevealFinding(id: "bloodTests", symbol: HealthGradeSource.bloodTests.symbol,
                                             title: count == 1 ? "Ett blodvärde utanför referens" : "\(count) blodvärden utanför referens",
                                             speech: "\(word) av dina blodvärden ligger utanför \(interval): \(list). Ditt vårdteam kan förklara vad det betyder för dig. Blodprover inom referens krävs för betyg A.",
                                             value: blood.value, context: blood.context, change: nil, trend: [], tone: .watch,
                                             tint: HealthGradeSource.bloodTests.resultTint))
        }
        if let diet = metrics.first(where: { $0.source == .nutrition }), !found.contains(where: { $0.id == "\(HealthGradeSource.nutrition)" }) {
            let missing = weakestNutrient.map { " Det som oftast saknas är \($0)." } ?? ""
            found.append(HealthRevealFinding(id: "\(HealthGradeSource.nutrition)", symbol: HealthGradeSource.nutrition.symbol,
                                             title: "Din kost är med",
                                             speech: "Jag har vägt in dina fotograferade måltider: kostbetyget är \(diet.value).\(missing)",
                                             value: diet.value, context: diet.context, change: nil, trend: diet.trend,
                                             tone: .steady, tint: HealthGradeSource.nutrition.resultTint))
        }
        if let sugar = metrics.first(where: { $0.source == .glucose }), !found.contains(where: { $0.id == "\(HealthGradeSource.glucose)" }) {
            found.append(HealthRevealFinding(id: "\(HealthGradeSource.glucose)", symbol: HealthGradeSource.glucose.symbol,
                                             title: "Ditt blodsocker är med",
                                             speech: "Jag har vägt in blodsockret från din sensor: \(sugar.value).",
                                             value: sugar.value, context: sugar.context, change: nil, trend: sugar.trend,
                                             tone: .steady, tint: HealthGradeSource.glucose.resultTint))
        }
        let records = metrics.filter { $0.trend.isEmpty && $0.source != .bloodTests && $0.source != .nutrition
            && $0.source != .glucose }
        if let lastRecord = records.last {
            let list = records.map { $0.value }
            let text = records.count > 1 ? list.dropLast().joined(separator: ", ") + " och " + lastRecord.value : lastRecord.value
            found.append(HealthRevealFinding(id: "records", symbol: "doc.text.magnifyingglass", title: "Din journal är med",
                                             speech: "Jag har också vägt in din journal: \(text).", value: "\(records.count) källor",
                                             context: "Röntgen och vaccinationer", change: nil, trend: [], tone: .steady,
                                             tint: Color(red: 0.72, green: 0.83, blue: 1.0)))
        }
        let order: [HealthRevealFinding.Tone] = [.good, .watch, .steady]
        return found.sorted { (order.firstIndex(of: $0.tone) ?? 0) < (order.firstIndex(of: $1.tone) ?? 0) }
    }
}
