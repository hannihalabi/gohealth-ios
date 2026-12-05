import Charts
import SwiftUI

/**
 Aktivitet: today's goals against where the day stands, and the week against the same goals. Nothing else; the
 measurements live on Home. Each goal is a column that fills towards its goal at the top, with a tick where the day's
 pace says it should be by now. A tap on a column opens that measurement's history.
 */
struct ActivityDashboard<History: View>: View {
    @ObservedObject var health: HealthStore
    var isBeta = false
    var refresh: () async -> Void = {}
    @ViewBuilder var history: (HealthReading) -> History

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var weekGoal = DailyGoal.steps
    /// 0 to 1 as the columns and bars rise when the page opens.
    @State private var grown: CGFloat = 0

    private let calendar = Calendar.current

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                todayPanel
                weekPanel
                if isBeta {
                    Text("Testdata")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .refreshable { await refresh() }
        .onAppear {
            guard grown < 1 else { return }
            if reduceMotion { grown = 1 } else { withAnimation(.easeOut(duration: 0.8)) { grown = 1 } }
        }
    }

    // MARK: Today

    private var todayPanel: some View {
        let goals = DailyGoal.allCases
        let progress = goals.map { goal in value(goal, on: .now).map { $0 / goal.target } }
        let reached = progress.filter { ($0 ?? 0) >= 1 }.count
        let overall = progress.map { min($0 ?? 0, 1) }.reduce(0, +) / Double(goals.count)

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Dagens mål")
                Spacer()
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(.swedish)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text("\(Int((overall * 100).rounded())) %")
                    .font(.system(size: 40, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(reached) av \(goals.count)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text("mål nådda")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            // One column per goal; on large text they wrap into two rows.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                     count: typeSize.isAccessibilitySize ? 3 : goals.count),
                      alignment: .center, spacing: 16) {
                ForEach(goals) { goal in
                    link(goal) {
                        GoalColumn(goal: goal, value: value(goal, on: .now), pace: pace(for: goal), grown: grown)
                    }
                }
            }

            paceLegend
        }
        .goalPanel()
    }

    /// What the tick on a column means, said once, with the tick itself.
    private var paceLegend: some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(GoalStyle.ink)
                .frame(width: 12, height: 2)
            Text("Takt just nu")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }

    /// Where an even day would be by now: nothing before seven, all of it by ten in the evening.
    private func pace(for goal: DailyGoal) -> Double? {
        guard goal.followsPace else { return nil }
        let start = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: .now) ?? .now
        let share = Date.now.timeIntervalSince(start) / (15 * 3600)
        return min(max(share, 0), 1)
    }

    // MARK: The week

    private var weekPanel: some View {
        let goal = weekGoal
        let days = (0..<7).map { offset -> GoalDay in
            let day = calendar.date(byAdding: .day, value: offset - 6, to: calendar.startOfDay(for: .now)) ?? .now
            return GoalDay(date: day, value: value(goal, on: day))
        }
        let met = days.filter { ($0.value ?? 0) >= goal.target }.count
        let measured = days.compactMap(\.value)
        let average = measured.isEmpty ? nil : measured.reduce(0, +) / Double(measured.count)

        return VStack(alignment: .leading, spacing: 16) {
            sectionLabel("Veckan")
            picker(goal)

            HStack(alignment: .lastTextBaseline) {
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text("\(met)/7")
                        .font(.system(size: 30, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("dagar nådde målet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let average {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(goal.format(average))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Text("snitt \(goal.unit)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)

            Chart {
                ForEach(days) { day in
                    let reached = (day.value ?? 0) >= goal.target
                    BarMark(x: .value("Dag", day.date, unit: .day), y: .value(goal.title, (day.value ?? 0) * grown),
                            width: .ratio(0.5))
                        .cornerRadius(2)
                        .foregroundStyle(reached ? goal.color : goal.color.opacity(0.28))
                }
                RuleMark(y: .value("Mål", goal.target))
                    .foregroundStyle(GoalStyle.ink.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .trailing, spacing: 2) {
                        Text("Mål \(goal.format(goal.target))")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...max(goal.target * 1.25, (measured.max() ?? 0) * 1.1))
            .environment(\.locale, .swedish)
            .frame(height: 150)
            .accessibilityLabel("\(goal.title): målet nått \(met) av 7 dagar")
        }
        .goalPanel()
    }

    /// A plain segmented control: the chosen goal on a white segment with a hairline, the others on grey.
    private func picker(_ selection: DailyGoal) -> some View {
        HStack(spacing: 0) {
            ForEach(DailyGoal.weekChoices) { goal in
                let selected = goal == selection
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { weekGoal = goal }
                } label: {
                    Text(goal.title)
                        .font(.footnote.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? GoalStyle.ink : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(.white)
                                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(GoalStyle.hairline) }
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    // MARK: Pieces

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    /// A tap opens the goal's history, where there is one.
    @ViewBuilder
    private func link<Label: View>(_ goal: DailyGoal, @ViewBuilder label: () -> Label) -> some View {
        if let key = goal.historyKey, let reading = health.readings.first(where: { $0.id == key }) {
            NavigationLink {
                history(reading)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                label()
            }
            .buttonStyle(.plain)
        } else {
            label()
        }
    }

    // MARK: Data

    /// The goal's value for a day: the day's total, training minutes from the workouts, or the night that ended that
    /// morning. nil where nothing was recorded.
    private func value(_ goal: DailyGoal, on day: Date) -> Double? {
        switch goal {
        case .training:
            let minutes = health.workouts
                .filter { $0.start.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
                .compactMap(\.minutes)
            return minutes.isEmpty ? (calendar.isDateInToday(day) ? 0 : nil) : minutes.reduce(0, +)
        case .steps:
            return health.stepHistory.first { calendar.isDate($0.date, inSameDayAs: day) }?.count
        default:
            guard let key = goal.historyKey else { return nil }
            let values = (health.metricHistory[key] ?? [])
                .filter { calendar.isDate($0.date, inSameDayAs: day) }
                .compactMap(\.numericValue)
            return values.isEmpty ? nil : values.reduce(0, +)
        }
    }
}

// MARK: - Goals

private enum DailyGoal: String, CaseIterable, Identifiable {
    case steps, energy, distance, flights, training, sleep

    var id: Self { self }

    static let weekChoices: [DailyGoal] = [.steps, .energy, .training, .sleep]

    var title: String {
        switch self {
        case .steps: "Steg"
        case .energy: "Energi"
        case .distance: "Distans"
        case .flights: "Trappor"
        case .training: "Träning"
        case .sleep: "Sömn"
        }
    }

    var unit: String {
        switch self {
        case .steps: "steg"
        case .energy: "kcal"
        case .distance: "km"
        case .flights: "vån."
        case .training: "min"
        case .sleep: "tim"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .energy: "flame"
        case .distance: "point.topleft.down.to.point.bottomright.curvepath"
        case .flights: "figure.stairs"
        case .training: "stopwatch"
        case .sleep: "moon"
        }
    }

    /// Everyday goals, until the patient can set their own.
    var target: Double {
        switch self {
        case .steps: 10_000
        case .energy: 500
        case .distance: 8
        case .flights: 10
        case .training: 30
        case .sleep: 8
        }
    }

    /// Muted, solid colours: one per goal, nothing glowing.
    var color: Color {
        switch self {
        case .steps: Color(red: 0.16, green: 0.40, blue: 0.80)
        case .energy: Color(red: 0.84, green: 0.40, blue: 0.16)
        case .distance: Color(red: 0.12, green: 0.54, blue: 0.40)
        case .flights: Color(red: 0.42, green: 0.36, blue: 0.74)
        case .training: Color(red: 0.62, green: 0.18, blue: 0.40)
        case .sleep: Color(red: 0.26, green: 0.30, blue: 0.56)
        }
    }

    /// Accumulating goals have a pace through the day; last night's sleep and a workout do not.
    var followsPace: Bool { self != .sleep && self != .training }

    /// The measurement behind the goal, for its history and daily values.
    var historyKey: String? {
        switch self {
        case .steps: "steps"
        case .energy: "active-energy"
        case .distance: "distance"
        case .flights: "flights"
        case .sleep: "sleep"
        case .training: nil
        }
    }

    func format(_ value: Double) -> String {
        switch self {
        case .distance, .sleep: value.formatted(.number.precision(.fractionLength(1)).locale(.swedish))
        default: Int(value.rounded()).formatted(.number.locale(.swedish))
        }
    }
}

private struct GoalDay: Identifiable {
    let date: Date
    let value: Double?
    var id: Date { date }
}

/// The serious panel style Aktivitet and Kost share.
enum GoalStyle {
    static let page = Color(red: 0.955, green: 0.958, blue: 0.966)
    static let ink = Color(red: 0.12, green: 0.13, blue: 0.16)
    static let hairline = Color.black.opacity(0.08)
}

private extension Locale {
    static let swedish = Locale(identifier: "sv_SE")
}

/// A goal as a column: the top is the goal, the fill is the day so far, the tick is where an even day would be now.
/// Past the goal the column is full and a small mark sits on top.
private struct GoalColumn: View {
    let goal: DailyGoal
    let value: Double?
    let pace: Double?
    let grown: CGFloat

    private let height: CGFloat = 112
    private let width: CGFloat = 22

    var body: some View {
        let progress = value.map { $0 / goal.target } ?? 0
        let fill = min(progress, 1) * grown
        VStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(goal.color.opacity(0.12))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(goal.color)
                    .frame(height: height * fill)
            }
            .frame(width: width, height: height)
            // Over the column, so the wider tick never widens the column itself.
            .overlay(alignment: .bottom) {
                if let pace {
                    Rectangle()
                        .fill(GoalStyle.ink)
                        .frame(width: width + 8, height: 2)
                        .offset(y: -height * pace + 1)
                }
            }
            .overlay(alignment: .top) {
                if progress >= 1 {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.top, 5)
                }
            }

            VStack(spacing: 2) {
                Image(systemName: goal.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(goal.color)
                    .frame(height: 14)
                Text(value == nil ? "—" : "\(Int((progress * 100).rounded())) %")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(goal.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(goal.title): \(value.map { "\(goal.format($0)) av \(goal.format(goal.target)) \(goal.unit)" } ?? "ingen mätning")")
    }
}

extension View {
    /// A white panel with a hairline edge and modest corners; no shadow, no glow.
    func goalPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(GoalStyle.hairline) }
    }
}
