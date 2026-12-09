import Charts
import SwiftUI

/**
 Träning, opened from the column on Aktivitet: this week as two rings, the week against 150 minutes around today against
 30, the streak of weeks that got there, personal bests, twelve weeks of minutes by kind, the last 30 days' mix, the run
 pace and the latest sessions. Each panel comes alive as it scrolls into view. Everything comes from the workouts in
 Apple Hälsa.
 */
struct TrainingDetailView: View {
    @ObservedObject var health: HealthStore
    var isBeta = false

    var body: some View {
        let log = TrainingLog(sessions: health.workouts.compactMap(TrainingSession.init), now: .now, calendar: .current)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if log.isEmpty {
                    ContentUnavailableView("Inga träningspass ännu", systemImage: "figure.run",
                                           description: Text("Pass från klockan och andra appar i Apple Hälsa visas här."))
                        .padding(.top, 40)
                } else {
                    TrainingWeekPanel(log: log)
                    TrainingStreakPanel(log: log)
                        .modifier(PanelEntrance())
                    TrainingRecordsPanel(log: log)
                        .modifier(PanelEntrance())
                    TrainingWeeksPanel(log: log)
                        .modifier(PanelEntrance())
                    TrainingMixPanel(log: log)
                        .modifier(PanelEntrance())
                    if log.runs(days: TrainingPacePanel.days).count >= 3 {
                        TrainingPacePanel(log: log)
                            .modifier(PanelEntrance())
                    }
                    TrainingSessionsPanel(log: log)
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
        .navigationTitle("Träning")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension TrainingSession {
    init?(_ workout: WorkoutReading) {
        guard let start = workout.start, let minutes = workout.minutes else { return nil }
        self.init(id: workout.id, title: workout.title, kind: TrainingKind(symbol: workout.symbol), start: start,
                  minutes: minutes, kilometers: workout.kilometers)
    }
}

enum TrainingPalette {
    /// The week ring: Aktivitet's training colour.
    static let week = BalancePalette.training
    /// The day ring, a lighter shade of the same.
    static let today = Color(red: 0.91, green: 0.38, blue: 0.56)
    static let gold = DetailPalette.gold
    static let better = DetailPalette.better

    static func kind(_ kind: TrainingKind) -> Color {
        switch kind {
        case .running: BalancePalette.training
        case .cycling: BalancePalette.steps
        case .strength: BalancePalette.energy
        case .walking: BalancePalette.distance
        case .swimming: Color(red: 0.10, green: 0.55, blue: 0.70)
        case .hiking: Color(red: 0.50, green: 0.42, blue: 0.20)
        case .other: Color(red: 0.42, green: 0.36, blue: 0.74)
        }
    }
}

private extension Locale {
    static let swedishTraining = Locale(identifier: "sv_SE")
}

// MARK: - This week

private struct TrainingWeekPanel: View {
    let log: TrainingLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let week = log.thisWeek
        let today = log.minutes(on: log.now)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Den här veckan")
                Spacer()
                Text("Vecka \(log.weekNumber(log.now))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .center, spacing: 22) {
                ZStack {
                    ProgressRing(progress: week.minutes / TrainingLog.weeklyGoal * shown, color: TrainingPalette.week,
                                 lineWidth: 16)
                    ProgressRing(progress: today / TrainingLog.dailyGoal * shown, color: TrainingPalette.today,
                                 lineWidth: 12)
                        .padding(21)
                    VStack(spacing: -2) {
                        CountingText(value: week.minutes * shown)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                        Text("min")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 150, height: 150)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Int(week.minutes.rounded())) av 150 minuter den här veckan, \(Int(today.rounded())) av 30 i dag")

                VStack(alignment: .leading, spacing: 14) {
                    legend(TrainingPalette.week, "Veckan", value: week.minutes, goal: TrainingLog.weeklyGoal)
                    legend(TrainingPalette.today, "Idag", value: today, goal: TrainingLog.dailyGoal)
                    HStack(spacing: 6) {
                        Image(systemName: "figure.mixed.cardio")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("\(week.sessions.count) pass")
                            .font(.caption.weight(.semibold))
                    }
                }
                Spacer(minLength: 0)
            }

            milestone(week)
            dayStrip
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.3))
    }

    private func legend(_ color: Color, _ title: String, value: Double, goal: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            (Text("\(Int(value.rounded()))").font(.title3.weight(.bold))
                + Text(" / \(Int(goal)) min").font(.caption).foregroundColor(.secondary))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    /// What is left of the week, or that it is done.
    private func milestone(_ week: TrainingLog.Week) -> some View {
        let left = TrainingLog.weeklyGoal - week.minutes
        let symbol: String
        let text: String
        if left <= 0 {
            symbol = "checkmark.seal.fill"
            let extra = Int((-left).rounded())
            text = extra > 0 ? "Veckans mål är nått · \(extra) min extra" : "Veckans mål är nått"
        } else {
            symbol = "flag.checkered"
            let days = log.daysLeftInWeek
            let perDay = Int((left / Double(days) / 5).rounded(.up)) * 5
            text = days > 1
                ? "\(Int(left.rounded(.up))) min kvar · ca \(perDay) min om dagen räcker"
                : "\(Int(left.rounded(.up))) min kvar till veckans mål"
        }
        return HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(text)
                .lineLimit(2)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(TrainingPalette.week)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TrainingPalette.week.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Monday to Sunday as small columns; the days to come are empty.
    private var dayStrip: some View {
        let days = log.thisWeekDays
        let letters = ["M", "T", "O", "T", "F", "L", "S"]
        let top = max(60, days.compactMap(\.minutes).max() ?? 0)
        let height: CGFloat = 46
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                let minutes = day.minutes ?? 0
                let isToday = log.calendar.isDate(day.date, inSameDayAs: log.now)
                VStack(spacing: 5) {
                    Text(minutes > 0 ? "\(Int(minutes.rounded()))" : " ")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    ZStack(alignment: .bottom) {
                        Capsule()
                            .fill(day.minutes == nil ? Color.black.opacity(0.04) : TrainingPalette.week.opacity(0.1))
                        if minutes > 0 {
                            Capsule()
                                .fill(LinearGradient(colors: [TrainingPalette.today, TrainingPalette.week],
                                                     startPoint: .top, endPoint: .bottom))
                                .opacity(minutes >= TrainingLog.dailyGoal ? 1 : 0.55)
                                .frame(height: max(14, height * min(minutes / top, 1)) * shown)
                        }
                    }
                    .frame(width: 14, height: height)
                    Text(letters[index])
                        .font(.caption2.weight(isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? GoalStyle.ink : .secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background {
                            if isToday { Capsule().fill(TrainingPalette.week.opacity(0.12)) }
                        }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).locale(.swedishTraining)) + ": "
                                    + (day.minutes == nil ? "inte än" : "\(Int(minutes.rounded())) minuter"))
            }
        }
    }
}

// MARK: - Streak

private struct TrainingStreakPanel: View {
    let log: TrainingLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let streak = log.streak
        VStack(alignment: .leading, spacing: 14) {
            PanelLabel("Svit")
            HStack(spacing: 14) {
                StreakFlame(shown: shown)
                VStack(alignment: .leading, spacing: 2) {
                    Text(streak.current > 0 ? "\(TrainingLog.weeks(streak.current)) i rad" : "Starta en svit")
                        .font(.title3.weight(.bold))
                    Text(streak.current > 0 ? "med minst 150 min i veckan" : "Nå 150 min på en vecka")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if streak.best > 0 || streak.current > 0 {
                StreakBar(current: streak.current, best: streak.best, pending: !streak.includesThisWeek,
                          partial: log.thisWeek.minutes / TrainingLog.weeklyGoal, shown: shown, unit: "veckor")
            }
            Text(note(streak))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.2))
    }

    private func note(_ streak: TrainingLog.Streak) -> String {
        let left = Int((TrainingLog.weeklyGoal - log.thisWeek.minutes).rounded(.up))
        if !streak.includesThisWeek {
            return streak.current > 0
                ? "Håll sviten vid liv: \(left) min kvar den här veckan."
                : "\(left) min kvar den här veckan."
        }
        if streak.current >= streak.best { return "Din längsta svit hittills." }
        return "\(TrainingLog.weeks(streak.best - streak.current)) kvar till ditt rekord."
    }
}

// MARK: - Personal bests

private struct TrainingRecordsPanel: View {
    let log: TrainingLog

    var body: some View {
        let records = log.records
        let streak = log.streak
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
                               detail: detail(record), badge: badge(record, streak), index: index)
                }
            }
        }
        .goalPanel()
    }

    /// How far back the bests reach.
    private var span: String {
        guard let oldest = log.sessions.last?.start else { return "" }
        if oldest < log.calendar.date(byAdding: .day, value: -330, to: log.now) ?? log.now { return "Senaste året" }
        return "Sedan " + oldest.formatted(.dateTime.day().month(.abbreviated).locale(.swedishTraining))
    }

    private func symbol(_ kind: TrainingLog.RecordKind) -> String {
        switch kind {
        case .longestSession: "stopwatch.fill"
        case .bestWeek: "calendar"
        case .longestStreak: "flame.fill"
        case .fastestPace: "bolt.fill"
        case .longestRun: "figure.run"
        case .longestRide: "bicycle"
        }
    }

    private func value(_ record: TrainingLog.Record) -> (String, String) {
        switch record.kind {
        case .longestSession, .bestWeek: ("\(Int(record.value.rounded()))", "min")
        case .longestStreak: ("\(Int(record.value))", record.value == 1 ? "vecka" : "veckor")
        case .fastestPace: (TrainingLog.pace(record.value), "/km")
        case .longestRun, .longestRide: (TrainingLog.kilometers(record.value), "km")
        }
    }

    private func detail(_ record: TrainingLog.Record) -> String {
        switch record.kind {
        case .bestWeek:
            return "Vecka \(log.weekNumber(record.date))"
        case .longestStreak:
            let first = log.calendar.date(byAdding: .weekOfYear, value: -(Int(record.value) - 1), to: record.date) ?? record.date
            return "v. \(log.weekNumber(first))–\(log.weekNumber(record.date))"
        default:
            guard let session = record.session else { return "" }
            let what = switch record.kind {
            case .longestSession: session.title
            case .fastestPace: session.kilometers.map { "\(TrainingLog.kilometers($0)) km" } ?? session.title
            default: TrainingLog.duration(session.minutes)
            }
            return "\(what) · \(TrainingDay.name(session.start, log: log))"
        }
    }

    private func badge(_ record: TrainingLog.Record, _ streak: TrainingLog.Streak) -> RecordTile.Badge? {
        if record.kind == .longestStreak { return streak.current >= streak.best && streak.current > 0 ? .ongoing : nil }
        return record.isNew ? .new : nil
    }
}

// MARK: - Weeks

private struct TrainingWeeksPanel: View {
    let log: TrainingLog
    @State private var shown: CGFloat = 0
    @State private var selection: Date?

    var body: some View {
        let weeks = log.weeks(12)
        let kinds = TrainingKind.allCases.filter { kind in weeks.contains { $0.minutes(kind) > 0 } }
        let top = max(TrainingLog.weeklyGoal * 1.3, (weeks.map(\.minutes).max() ?? 0) * 1.12)
        let selected = weeks.first { $0.start == selection }
        // The weeks as named slots, so a bar sits on its own week and an empty week keeps its place.
        let names = weeks.map { "v. \(log.weekNumber($0.start))" }
        let labelled = names.enumerated().filter { (names.count - 1 - $0.offset) % 3 == 0 }.map(\.element)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Minuter per vecka")
                Spacer()
                Text("12 veckor")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            summary(selected, weeks: weeks)

            Chart {
                ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                    ForEach(kinds) { kind in
                        let minutes = week.minutes(kind)
                        if minutes > 0 {
                            BarMark(x: .value("Vecka", names[index]),
                                    y: .value("Minuter", minutes * shown), width: .ratio(0.62))
                                .cornerRadius(2)
                                .foregroundStyle(TrainingPalette.kind(kind))
                                .opacity(selected == nil || selected?.start == week.start ? 1 : 0.3)
                        }
                    }
                }
                RuleMark(y: .value("Mål", TrainingLog.weeklyGoal))
                    .foregroundStyle(GoalStyle.ink.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .chartYScale(domain: 0...top)
            .chartXScale(domain: names)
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
                AxisMarks(position: .leading, values: .stride(by: 50)) { _ in
                    AxisGridLine().foregroundStyle(GoalStyle.hairline)
                    AxisValueLabel()
                }
            }
            .chartLegend(.hidden)
            .chartOverlay { proxy in
                // A tap shows a week in the summary; a second tap on it goes back to the average.
                GeometryReader { geometry in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame,
                                  let name: String = proxy.value(atX: location.x - geometry[plot].minX),
                                  let index = names.firstIndex(of: name) else { return }
                            let week = weeks[index]
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selection = selection == week.start ? nil : week.start
                            }
                        }
                }
            }
            .frame(height: 190)
            .accessibilityLabel("Träningsminuter per vecka de senaste 12 veckorna")

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 8, alignment: .leading)], alignment: .leading,
                      spacing: 6) {
                ForEach(kinds) { kind in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(TrainingPalette.kind(kind)).frame(width: 8, height: 8)
                        Text(kind.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 5) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 4))
                        path.addLine(to: CGPoint(x: 14, y: 4))
                    }
                    .stroke(GoalStyle.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: 14, height: 8)
                    Text("Mål 150 min")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.0))
    }

    /// The chosen week, or the last four weeks against the four before.
    @ViewBuilder
    private func summary(_ selected: TrainingLog.Week?, weeks: [TrainingLog.Week]) -> some View {
        if let selected {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("\(Int(selected.minutes.rounded())) min")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("vecka \(log.weekNumber(selected.start)) · \(selected.sessions.count) pass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if selected.reached {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(TrainingPalette.week)
                }
            }
        } else {
            let whole = weeks.dropLast().suffix(4)
            let mean = whole.reduce(0) { $0 + $1.minutes } / Double(max(whole.count, 1))
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("\(Int(mean.rounded())) min")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("i snitt, senaste 4 veckorna")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let change = log.monthChange, change.before > 0 {
                    let percent = Int(((change.recent - change.before) / change.before * 100).rounded())
                    if percent != 0 {
                        HStack(spacing: 3) {
                            Image(systemName: percent > 0 ? "arrow.up.right" : "arrow.down.right")
                            Text("\(percent > 0 ? "+" : "−")\(abs(percent)) %")
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(percent > 0 ? TrainingPalette.better : BalancePalette.energy)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((percent > 0 ? TrainingPalette.better : BalancePalette.energy).opacity(0.1), in: Capsule())
                        .accessibilityLabel("\(percent) procent mot de fyra veckorna innan")
                    }
                }
            }
        }
    }
}

// MARK: - Mix

private struct TrainingMixPanel: View {
    let log: TrainingLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let shares = log.mix(days: 30)
        let total = shares.reduce(0) { $0 + $1.minutes }
        let recent = log.sessions.filter { $0.start >= log.since(days: 30) }
        let activeDays = Set(recent.map { log.calendar.startOfDay(for: $0.start) }).count
        let distance = recent.compactMap(\.kilometers).reduce(0, +)
        VStack(alignment: .leading, spacing: 16) {
            PanelLabel("Senaste 30 dagarna")
            if shares.isEmpty {
                Text("Inga pass de senaste 30 dagarna.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 18) {
                    Chart {
                        ForEach(shares) { share in
                            SectorMark(angle: .value("Minuter", share.minutes * shown), innerRadius: .ratio(0.68),
                                       angularInset: 1.5)
                                .cornerRadius(3)
                                .foregroundStyle(TrainingPalette.kind(share.kind))
                        }
                        // The rest of the circle, empty, so the ring sweeps round as it opens.
                        SectorMark(angle: .value("Minuter", total * (1 - shown)), innerRadius: .ratio(0.68))
                            .foregroundStyle(Color.clear)
                    }
                    .chartLegend(.hidden)
                    .frame(width: 128, height: 128)
                    .overlay {
                        VStack(spacing: 0) {
                            Text(TrainingLog.duration(total))
                                .font(.footnote.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text("\(recent.count) pass")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 68)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(TrainingLog.duration(total)) på \(recent.count) pass")

                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(shares.prefix(5)) { share in
                            HStack(spacing: 7) {
                                Image(systemName: share.kind.symbol)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(TrainingPalette.kind(share.kind), in: Circle())
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(share.kind.title)
                                        .font(.caption.weight(.semibold))
                                    Text(TrainingLog.duration(share.minutes))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Text("\(Int((share.minutes / total * 100).rounded())) %")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }

                HStack(spacing: 8) {
                    stat("\(activeDays)", "aktiva dagar")
                    stat(TrainingLog.duration(total / Double(max(recent.count, 1))), "per pass")
                    if distance > 0 {
                        stat("\(Int(distance.rounded())) km", "distans")
                    }
                }
            }
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.1))
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Pace

private struct TrainingPacePanel: View {
    /// Half a year of runs.
    static let days = 182

    let log: TrainingLog
    @State private var shown: CGFloat = 0

    var body: some View {
        let runs = Array(log.runs(days: Self.days).suffix(26))
        let paces = runs.compactMap(\.pace)
        let mean = paces.reduce(0, +) / Double(max(paces.count, 1))
        let trend = TrainingLog.paceTrend(runs)
        let fastest = runs.min { ($0.pace ?? .infinity) < ($1.pace ?? .infinity) }
        let low = (paces.min() ?? 5) - 0.2
        let high = (paces.max() ?? 7) + 0.2
        let step = high - low > 1.6 ? 0.5 : 0.25
        let ticks = Array(stride(from: (low / step).rounded(.up) * step, through: high, by: step))
        // Faster is higher: the chart draws minus the pace.
        let y: (Double) -> Double = { pace in -(mean + (pace - mean) * Double(shown)) }

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Löptempo")
                Spacer()
                Text("min per km")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                if let latest = runs.last?.pace {
                    (Text(TrainingLog.pace(latest)).font(.system(size: 26, weight: .bold, design: .rounded))
                        + Text(" /km").font(.caption.weight(.semibold)).foregroundColor(.secondary))
                        .monospacedDigit()
                    Text("senaste rundan")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let trend {
                    trendChip(trend.first - trend.last)
                }
            }

            Chart {
                ForEach(runs) { run in
                    if let pace = run.pace {
                        LineMark(x: .value("Dag", run.start), y: .value("Tempo", y(pace)), series: .value("Serie", "Tempo"))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(TrainingPalette.week)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        PointMark(x: .value("Dag", run.start), y: .value("Tempo", y(pace)))
                            .symbolSize(run.id == fastest?.id ? 80 : 22)
                            .foregroundStyle(run.id == fastest?.id ? TrainingPalette.gold : TrainingPalette.week)
                            .annotation(position: .top, spacing: 4) {
                                if run.id == fastest?.id {
                                    Text("Bäst")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(TrainingPalette.gold)
                                        .opacity(Double(shown))
                                }
                            }
                    }
                }
                if let trend, let first = runs.first, let last = runs.last {
                    LineMark(x: .value("Dag", first.start), y: .value("Tempo", y(trend.first)), series: .value("Serie", "Trend"))
                        .foregroundStyle(TrainingPalette.better.opacity(0.75))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    LineMark(x: .value("Dag", last.start), y: .value("Tempo", y(trend.last)), series: .value("Serie", "Trend"))
                        .foregroundStyle(TrainingPalette.better.opacity(0.75))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            .chartYScale(domain: -high ... -low)
            .chartYAxis {
                AxisMarks(position: .leading, values: ticks.map { -$0 }) { value in
                    AxisGridLine().foregroundStyle(GoalStyle.hairline)
                    AxisValueLabel {
                        if let minus = value.as(Double.self) {
                            Text(TrainingLog.pace(-minus))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .environment(\.locale, .swedishTraining)
            .frame(height: 170)
            .accessibilityLabel("Löptempo för de senaste \(runs.count) rundorna")
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.1))
    }

    /// Positive when the line runs faster.
    private func trendChip(_ faster: Double) -> some View {
        let seconds = Int((abs(faster) * 60).rounded())
        let better = faster > 0
        let text = seconds < 5 ? "Jämnt tempo" : "\(TrainingLog.pace(abs(faster))) \(better ? "snabbare" : "långsammare")"
        let color = seconds < 5 ? Color.secondary : (better ? TrainingPalette.better : BalancePalette.energy)
        return HStack(spacing: 3) {
            if seconds >= 5 { Image(systemName: better ? "bolt.fill" : "tortoise.fill") }
            Text(text)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.1), in: Capsule())
    }
}

// MARK: - Sessions

private struct TrainingSessionsPanel: View {
    let log: TrainingLog

    var body: some View {
        let holders = Set(log.records.compactMap { $0.session?.id })
        let latest = Array(log.sessions.prefix(8))
        let longest = latest.map(\.minutes).max() ?? 1
        VStack(alignment: .leading, spacing: 0) {
            PanelLabel("Senaste passen")
                .padding(.bottom, 10)
            ForEach(Array(latest.enumerated()), id: \.element.id) { index, session in
                if index > 0 {
                    Divider().padding(.leading, 50)
                }
                row(session, isRecord: holders.contains(session.id), share: session.minutes / longest)
            }
        }
        .goalPanel()
    }

    private func row(_ session: TrainingSession, isRecord: Bool, share: Double) -> some View {
        let color = TrainingPalette.kind(session.kind)
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: session.kind.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 38, height: 38)
                .background(color.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(session.title)
                        .font(.subheadline.weight(.semibold))
                    if isRecord {
                        Image(systemName: "medal.fill")
                            .font(.caption)
                            .foregroundStyle(TrainingPalette.gold)
                            .accessibilityLabel("Personbästa")
                    }
                }
                Text(TrainingDay.name(session.start, log: log) + " · "
                     + session.start.formatted(.dateTime.hour().minute().locale(.swedishTraining)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                GeometryReader { geometry in
                    Capsule()
                        .fill(color.opacity(0.7))
                        .frame(width: max(6, geometry.size.width * share))
                }
                .frame(height: 3)
                .accessibilityHidden(true)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(TrainingLog.duration(session.minutes))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                if let kilometers = session.kilometers {
                    Text("\(TrainingLog.kilometers(kilometers)) km" + (session.pace.map { " · \(TrainingLog.pace($0)) /km" } ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

private enum TrainingDay {
    /// "idag", "igår" or "tis 8 dec.".
    static func name(_ date: Date, log: TrainingLog) -> String {
        if log.calendar.isDate(date, inSameDayAs: log.now) { return "Idag" }
        if let yesterday = log.calendar.date(byAdding: .day, value: -1, to: log.now),
           log.calendar.isDate(date, inSameDayAs: yesterday) { return "Igår" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(.swedishTraining))
    }
}
