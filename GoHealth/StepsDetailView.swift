import Charts
import SwiftUI

/**
 Steg, opened from the column on Aktivitet: today as a ring against 10 000, the streak of days that got there, personal
 bests and the year so far, steps over 30 days, 12 weeks or 12 months, which weekdays you walk the most, how the days
 spread over activity levels, and every day as a list. Each panel comes alive as it scrolls into view. The days come
 from Apple Hälsa, with Garmin's steps first while the watch is worn.
 */
struct StepsDetailView: View {
    @ObservedObject var health: HealthStore
    var isBeta = false

    var body: some View {
        let log = StepLog(days: health.stepHistory.map { ($0.date, $0.count) }, now: .now, calendar: .current)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if log.isEmpty {
                    ContentUnavailableView("Inga steg ännu", systemImage: "figure.walk",
                                           description: Text("Steg från telefonen och klockan i Apple Hälsa visas här."))
                        .padding(.top, 40)
                } else {
                    StepsTodayPanel(log: log, kilometers: kilometersToday)
                    StepsStreakPanel(log: log)
                        .modifier(PanelEntrance())
                    StepsRecordsPanel(log: log)
                        .modifier(PanelEntrance())
                    StepsTrendPanel(log: log)
                        .modifier(PanelEntrance())
                    StepsWeekdayPanel(log: log)
                        .modifier(PanelEntrance())
                    StepsLevelsPanel(log: log)
                        .modifier(PanelEntrance())
                }
                allDays
                    .modifier(PanelEntrance())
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
        .navigationTitle("Steg")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await health.refresh() }
    }

    /// Today's distance from Apple Hälsa, where there is one.
    private var kilometersToday: Double? {
        health.metricHistory["distance"]?
            .first { Calendar.current.isDateInToday($0.date) }?
            .numericValue
    }

    /// The plain list of every day, as before, and where the numbers come from.
    private var allDays: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink {
                StepHistoryView(health: health)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(StepsPalette.main)
                        .frame(width: 32, height: 32)
                        .background(StepsPalette.main.opacity(0.1), in: Circle())
                    Text("Alla dagar")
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
            Text("Har du en Garmin-klocka räknas klockans steg när du bär den.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }
}

enum StepsPalette {
    /// Aktivitet's colour for steps.
    static let main = BalancePalette.steps
    static let light = Color(red: 0.38, green: 0.64, blue: 0.98)

    /// A chart bar: the level's colour, and a gradient for a day at the goal.
    static func bar(_ level: StepLog.Level) -> AnyShapeStyle {
        level == .goal
            ? AnyShapeStyle(LinearGradient(colors: [light, main], startPoint: .top, endPoint: .bottom))
            : AnyShapeStyle(self.level(level))
    }

    static func name(_ level: StepLog.Level) -> String {
        switch level {
        case .low: "Låg"
        case .some: "Måttlig"
        case .active: "Aktiv"
        case .goal: "Mycket aktiv"
        }
    }

    static func level(_ level: StepLog.Level) -> Color {
        switch level {
        case .low: Color(red: 0.86, green: 0.88, blue: 0.92)
        case .some: Color(red: 0.70, green: 0.79, blue: 0.94)
        case .active: light
        case .goal: main
        }
    }
}

private extension Locale {
    static let swedishSteps = Locale(identifier: "sv_SE")
}

private enum StepsDay {
    /// "Idag", "Igår" or "lör 12 jul.".
    static func name(_ date: Date, log: StepLog) -> String {
        if log.calendar.isDate(date, inSameDayAs: log.now) { return "Idag" }
        if log.calendar.isDate(date, inSameDayAs: log.day(1)) { return "Igår" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(.swedishSteps))
    }

    static func short(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(.swedishSteps))
    }
}

// MARK: - Today

private struct StepsTodayPanel: View {
    let log: StepLog
    let kilometers: Double?
    @State private var shown: CGFloat = 0

    var body: some View {
        let steps = log.todaySteps
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Idag")
                Spacer()
                Text(log.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(.swedishSteps)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .center, spacing: 22) {
                ZStack {
                    ProgressRing(progress: steps / StepLog.goal * shown, color: StepsPalette.main, lineWidth: 18,
                                 startColor: StepsPalette.light)
                    VStack(spacing: -1) {
                        CountingText(value: steps * shown, grouped: true)
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("steg")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 100)
                }
                .frame(width: 150, height: 150)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(StepLog.steps(steps)) av 10 000 steg i dag")

                VStack(alignment: .leading, spacing: 13) {
                    fact("Mål", StepLog.steps(StepLog.goal))
                    if let average = log.average(30) {
                        fact("Snitt, 30 dagar", StepLog.steps(average))
                    }
                    if let kilometers {
                        fact("Distans idag", kilometers.formatted(.number.precision(.fractionLength(1)).locale(.swedishSteps)) + " km")
                    }
                }
                Spacer(minLength: 0)
            }

            milestone(steps)

            let beaten = log.beaten(30)
            if beaten.beaten > 0 {
                HStack(spacing: 7) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .foregroundStyle(DetailPalette.better)
                    Text(beaten.beaten == beaten.of
                         ? "Redan fler steg än alla dina senaste \(beaten.of) dagar."
                         : "Redan fler steg än \(beaten.beaten) av dina senaste \(beaten.of) dagar.")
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
        }
        .accessibilityElement(children: .combine)
    }

    private func milestone(_ steps: Double) -> some View {
        let left = StepLog.goal - steps
        let symbol = left <= 0 ? "checkmark.seal.fill" : "figure.walk"
        let text = left <= 0
            ? (steps > StepLog.goal ? "Dagens mål är nått · \(StepLog.steps(-left)) extra" : "Dagens mål är nått")
            : "\(StepLog.steps(left)) steg kvar · ca \(StepLog.walkMinutes(left)) min promenad"
        return HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(text)
                .lineLimit(2)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(StepsPalette.main)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StepsPalette.main.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Streak

private struct StepsStreakPanel: View {
    let log: StepLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let streak = log.streak
        VStack(alignment: .leading, spacing: 14) {
            PanelLabel("Svit")
            HStack(spacing: 14) {
                StreakFlame(shown: shown)
                VStack(alignment: .leading, spacing: 2) {
                    Text(streak.current > 0 ? "\(StepLog.days(streak.current)) i rad" : "Starta en svit")
                        .font(.title3.weight(.bold))
                    Text(streak.current > 0 ? "med minst 10 000 steg om dagen" : "Nå 10 000 steg på en dag")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if streak.best > 0 || streak.current > 0 {
                StreakBar(current: streak.current, best: streak.best, pending: !streak.includesToday,
                          partial: log.todaySteps / StepLog.goal, shown: shown, unit: "dagar")
            }
            Text(note(streak))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.2))
    }

    private func note(_ streak: StepLog.Streak) -> String {
        let left = StepLog.steps(StepLog.goal - log.todaySteps)
        if !streak.includesToday {
            return streak.current > 0
                ? "Håll sviten vid liv: \(left) steg kvar idag."
                : "\(left) steg kvar idag för att starta en svit."
        }
        if streak.current >= streak.best { return "Din längsta svit hittills." }
        return "\(StepLog.days(streak.best - streak.current)) kvar till ditt rekord."
    }
}

// MARK: - Personal bests

private struct StepsRecordsPanel: View {
    let log: StepLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let records = log.records
        let streak = log.streak
        let year = log.year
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
                               detail: detail(record), badge: badge(record, streak), index: index,
                               ongoingColor: StepsPalette.main)
                }
            }

            if year.days > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("I år")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        stat(StepLog.compact(year.steps * shown), "steg")
                        stat("ca \(Int((year.steps * StepLog.stride * shown).rounded()).formatted(.number.locale(.swedishSteps))) km",
                             "till fots")
                        stat("\(Int((Double(year.goalDays) * shown).rounded()))", "dagar över 10 000")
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
        return "Sedan " + StepsDay.short(oldest)
    }

    private func symbol(_ kind: StepLog.RecordKind) -> String {
        switch kind {
        case .bestDay: "figure.walk"
        case .bestWeek: "calendar"
        case .bestMonth: "star.fill"
        case .longestStreak: "flame.fill"
        }
    }

    private func value(_ record: StepLog.Record) -> (String, String) {
        switch record.kind {
        case .bestDay: (StepLog.steps(record.value), "steg")
        case .bestWeek, .bestMonth: (StepLog.steps(record.value), "steg/dag")
        case .longestStreak: ("\(Int(record.value))", record.value == 1 ? "dag" : "dagar")
        }
    }

    private func detail(_ record: StepLog.Record) -> String {
        switch record.kind {
        case .bestDay:
            return StepsDay.name(record.date, log: log)
        case .bestWeek:
            return "Vecka \(log.calendar.component(.weekOfYear, from: record.date))"
        case .bestMonth:
            return record.date.formatted(.dateTime.month(.wide).year().locale(.swedishSteps))
        case .longestStreak:
            let first = log.calendar.date(byAdding: .day, value: -(Int(record.value) - 1), to: record.date) ?? record.date
            let sameMonth = log.calendar.isDate(first, equalTo: record.date, toGranularity: .month)
            let start = sameMonth ? "\(log.calendar.component(.day, from: first))" : StepsDay.short(first)
            return "\(start)–\(StepsDay.short(record.date))"
        }
    }

    private func badge(_ record: StepLog.Record, _ streak: StepLog.Streak) -> RecordTile.Badge? {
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
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Over time

private struct StepsTrendPanel: View {
    private enum Span: String, CaseIterable, Identifiable {
        case days = "30 dagar"
        case weeks = "12 veckor"
        case months = "12 mån"

        var id: Self { self }
    }

    let log: StepLog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var span = Span.days
    @State private var shown: CGFloat = 0
    @State private var selection: String?

    var body: some View {
        let bars = bars(span)
        let names = bars.map { name($0, span) }
        let labelled = Set(names.enumerated().filter { (names.count - 1 - $0.offset) % (span == .days ? 7 : 3) == 0 }.map(\.element))
        let means = span == .days ? StepLog.trailingMean(bars, window: 7) : []
        let top = max(StepLog.goal * 1.25, (bars.compactMap(\.value).max() ?? 0) * 1.1)
        let selected = names.firstIndex { $0 == selection }.map { bars[$0] }
        VStack(alignment: .leading, spacing: 14) {
            PanelLabel("Steg över tid")
            picker
            summary(bars, selected: selected)

            Chart {
                ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                    if let value = bar.value {
                        BarMark(x: .value("Period", names[index]), y: .value("Steg", value * shown), width: .ratio(0.62))
                            .cornerRadius(span == .days ? 2 : 3)
                            .foregroundStyle(StepsPalette.bar(StepLog.Level(value)))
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
                RuleMark(y: .value("Mål", StepLog.goal))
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
                AxisMarks(position: .leading, values: .stride(by: 5_000)) { value in
                    AxisGridLine().foregroundStyle(GoalStyle.hairline)
                    AxisValueLabel {
                        if let steps = value.as(Double.self) {
                            Text(StepLog.steps(steps))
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
            .accessibilityLabel("Steg \(span.rawValue)")

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8, alignment: .leading)], alignment: .leading,
                      spacing: 6) {
                ForEach(StepLog.Level.allCases.reversed()) { level in
                    legend(StepsPalette.bar(level), StepsPalette.name(level))
                }
                HStack(spacing: 5) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 4))
                        path.addLine(to: CGPoint(x: 14, y: 4))
                    }
                    .stroke(GoalStyle.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: 14, height: 8)
                    Text("Mål 10 000")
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

    private func bars(_ span: Span) -> [StepLog.Bar] {
        switch span {
        case .days: log.daily(30)
        case .weeks: log.periods(.weekOfYear, 12)
        case .months: log.periods(.month, 12)
        }
    }

    /// "9 dec.", "v. 47" or "jul" — unique within the chart, so a bar keeps its own slot.
    private func name(_ bar: StepLog.Bar, _ span: Span) -> String {
        switch span {
        case .days: StepsDay.short(bar.start)
        case .weeks: "v. \(log.calendar.component(.weekOfYear, from: bar.start))"
        case .months: bar.start.formatted(.dateTime.month(.abbreviated).locale(.swedishSteps))
        }
    }

    @ViewBuilder
    private func summary(_ bars: [StepLog.Bar], selected: StepLog.Bar?) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            if let selected, let value = selected.value {
                Text(StepLog.steps(value))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(span == .days ? "steg · \(StepsDay.name(selected.start, log: log))"
                                   : "steg/dag · \(name(selected, span))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if value >= StepLog.goal {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(StepsPalette.main)
                }
            } else {
                // Whole days, weeks or months: the one going on is left out, as in the average at the top.
                let values = bars.dropLast().compactMap(\.value)
                let mean = span == .days ? (log.average(30) ?? 0)
                                         : values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
                Text(StepLog.steps(mean))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("steg/dag i snitt")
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

private struct StepsWeekdayPanel: View {
    let log: StepLog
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
                        Text("Mest aktiv")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(Self.long[most.0].capitalized)
                            .font(.title3.weight(.bold))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Lugnast")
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
                        Text(mean.map { StepLog.steps($0) } ?? "–")
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(isMost ? StepsPalette.main : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.black.opacity(0.035))
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isMost
                                      ? AnyShapeStyle(LinearGradient(colors: [StepsPalette.light, StepsPalette.main],
                                                                     startPoint: .top, endPoint: .bottom))
                                      : AnyShapeStyle(StepsPalette.main.opacity(0.28)))
                                .frame(height: height * CGFloat((mean ?? 0) / top) * shown)
                        }
                        .frame(width: 26, height: height)
                        Text(Self.short[index])
                            .font(.caption2.weight(isMost ? .bold : .regular))
                            .foregroundStyle(isMost ? GoalStyle.ink : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Self.long[index]): \(mean.map { StepLog.steps($0) } ?? "inga") steg i snitt")
                }
            }
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.0))
    }
}

// MARK: - Levels

private struct StepsLevelsPanel: View {
    let log: StepLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let counts = log.levels(90)
        let total = max(counts.values.reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Aktivitetsnivå")
                Spacer()
                Text("90 dagar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(StepLog.Level.allCases.reversed()) { level in
                        let share = CGFloat(counts[level] ?? 0) / CGFloat(total)
                        if share > 0 {
                            Rectangle()
                                .fill(StepsPalette.level(level))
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
                ForEach(StepLog.Level.allCases.reversed()) { level in
                    let count = counts[level] ?? 0
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3).fill(StepsPalette.level(level)).frame(width: 10, height: 10)
                        Text(StepsPalette.name(level))
                            .font(.caption.weight(.semibold))
                        Text(level.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(StepLog.days(count))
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
