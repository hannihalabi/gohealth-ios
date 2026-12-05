import Charts
import SwiftUI

/**
 Aktivitet: today as rings, the week as a chart and every measurement as a small graph. Few words, the graphs carry
 it; a tap on a graph opens its whole history. The measurements that used to have their own tab live here too.
 */
struct ActivityDashboard<History: View>: View {
    @ObservedObject var health: HealthStore
    var isBeta = false
    var refresh: () async -> Void = {}
    @ViewBuilder var history: (HealthReading) -> History

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var weekMetric = ActivityMetric.steps
    @Namespace private var pickerSelection
    /// 0 to 1 as the rings and bars grow in when the page opens.
    @State private var grown: CGFloat = 0

    private let calendar = Calendar.current

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                todayCard
                weekCard

                heading("Hjärta och sömn")
                heartRow
                sleepCard

                if !measurementTiles.isEmpty || !lungReadings.isEmpty {
                    heading("Mätvärden")
                    // Pairs in two columns; an odd one out takes the whole width rather than standing alone.
                    let tiles = measurementTiles
                    let paired = columns.count == 2 && tiles.count.isMultiple(of: 2) == false ? Array(tiles.dropLast()) : tiles
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(paired, id: \.reading.id) { tile in
                            link(tile.reading) { measurementTile(tile) }
                        }
                    }
                    if paired.count < tiles.count, let last = tiles.last {
                        link(last.reading) { wideMeasurementTile(last) }
                    }
                    if !lungReadings.isEmpty {
                        lungCard
                    }
                }

                if !health.workouts.isEmpty {
                    heading("Träning")
                    trainingCard
                }

                Text(isBeta ? "Testdata" : "Från Apple Hälsa · Inte en medicinsk bedömning")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background { ActivityBackdrop() }
        .refreshable { await refresh() }
        .onAppear {
            guard grown < 1 else { return }
            if reduceMotion { grown = 1 } else { withAnimation(.spring(response: 1.1, dampingFraction: 0.86).delay(0.1)) { grown = 1 } }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .padding(.top, 10)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Today

    private var todayCard: some View {
        let rings: [ActivityMetric] = [.steps, .energy, .flights]
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("I dag")
                        .font(.title2.bold())
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(.swedish)).capitalizedFirst)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if isBeta {
                    Text("Testdata")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 9)
                        .background(Color.primary.opacity(0.05), in: Capsule())
                }
            }

            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
                                                      : AnyLayout(HStackLayout(spacing: 20))
            layout {
                ActivityRings(progress: rings.map { metric in today(metric.key).map { $0 / metric.goal } ?? 0 },
                              gradients: rings.map(\.colors), grown: grown)
                    .frame(width: 148, height: 148)
                    .accessibilityHidden(true)

                // The three rings, then distance, which has no ring of its own.
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(rings + [.distance]) { metric in
                        todayRow(metric, showsGoal: metric != .distance)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .activityCard(glow: [ActivityMetric.steps.colors[0], ActivityMetric.energy.colors[1]])
    }

    private func todayRow(_ metric: ActivityMetric, showsGoal: Bool) -> some View {
        let value = today(metric.key)
        return HStack(spacing: 10) {
            Image(systemName: metric.symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(LinearGradient(colors: metric.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value.map(metric.format) ?? "—")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(metric.unit)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    if showsGoal, let value, value >= metric.goal {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(metric.colors[0])
                    }
                }
                if showsGoal {
                    Text("av \(metric.format(metric.goal))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: The week

    private var weekCard: some View {
        let metric = weekMetric
        let days = daily(metric.key, days: 7)
        let earlier = daily(metric.key, days: 7, endingDaysAgo: 7)
        let average = mean(days.compactMap(\.value))
        let earlierAverage = mean(earlier.compactMap(\.value))
        let change = average.flatMap { now in earlierAverage.flatMap { $0 > 0 ? (now - $0) / $0 * 100 : nil } }

        return VStack(alignment: .leading, spacing: 14) {
            metricPicker(metric)

            link(reading(metric.key)) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(average.map(metric.format) ?? "—")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("\(metric.unit) per dag")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        if let change, abs(change) >= 1 {
                            ChangeBadge(percent: change)
                        }
                    }

                    Chart {
                        ForEach(days) { day in
                            BarMark(x: .value("Dag", day.date, unit: .day),
                                    y: .value(metric.title, (day.value ?? 0) * grown),
                                    width: .ratio(0.62))
                                .cornerRadius(7)
                                .foregroundStyle(calendar.isDateInToday(day.date)
                                                 ? AnyShapeStyle(LinearGradient(colors: metric.colors.reversed(), startPoint: .bottom, endPoint: .top))
                                                 : AnyShapeStyle(metric.colors[0].opacity(0.28)))
                        }
                        RuleMark(y: .value("Mål", metric.goal))
                            .foregroundStyle(metric.colors[0].opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                        }
                    }
                    .chartYAxis(.hidden)
                    .chartYScale(domain: 0...max(metric.goal * 1.15, (days.compactMap(\.value).max() ?? 0) * 1.08))
                    .environment(\.locale, .swedish)
                    .frame(height: 150)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(metric.title), snitt \(average.map(metric.format) ?? "saknas") \(metric.unit) per dag senaste veckan")
        }
        .activityCard()
    }

    /// Four equal segments; the chosen one fills with its colour and slides between them.
    private func metricPicker(_ metric: ActivityMetric) -> some View {
        HStack(spacing: 2) {
            ForEach(ActivityMetric.allCases) { option in
                let selected = option == metric
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85)) { weekMetric = option }
                } label: {
                    Text(option.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(selected ? .white : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(LinearGradient(colors: option.colors, startPoint: .leading, endPoint: .trailing))
                                    .matchedGeometryEffect(id: "metric", in: pickerSelection)
                                    .shadow(color: option.colors[0].opacity(0.35), radius: 6, y: 2)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.05), in: Capsule())
    }

    // MARK: Heart and sleep

    /// Pulse and HRV side by side, as tall as each other.
    private var heartRow: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12))
                                                  : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            link(reading("heart-rate")) { pulseTile }
            link(reading("hrv")) { hrvTile }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var pulseTile: some View {
        let pulse = health.heartRateHistory.first?.beatsPerMinute
        let resting = health.restingHeartRateHistory.first?.beatsPerMinute
        return VStack(alignment: .leading, spacing: 6) {
            tileTitle("Puls", symbol: "heart.fill", color: ActivityPalette.pulse[0])
            PulseGauge(value: pulse, grown: grown)
                .frame(height: 78)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(resting.map { Int($0.rounded()).formatted() } ?? "—")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text("vilopuls")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .activityTile()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Puls \(pulse.map { "\(Int($0.rounded())) slag per minut" } ?? "saknas"), vilopuls \(resting.map { "\(Int($0.rounded()))" } ?? "saknas")")
    }

    private var hrvTile: some View {
        let points = daily("hrv", days: 14)
        let latest = reading("hrv")?.value
        return VStack(alignment: .leading, spacing: 6) {
            tileTitle("HRV", symbol: "waveform.path.ecg", color: ActivityPalette.calm[0])
            valueLine(latest, unit: "ms")
            Spacer(minLength: 0)
            Sparkline(points: points, colors: ActivityPalette.calm, grown: grown)
                .frame(height: 64)
        }
        .activityTile()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pulsvariation \(latest ?? "saknas") millisekunder")
    }

    private var sleepCard: some View {
        let nights = daily("sleep", days: 7)
        let last = health.metricHistory["sleep"]?.first?.numericValue
        return link(reading("sleep")) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    tileTitle("Sömn", symbol: "moon.stars.fill", color: ActivityPalette.sleep[0])
                    Text(last.map(Self.hoursAndMinutes) ?? "—")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let average = mean(nights.compactMap(\.value)) {
                        Text("snitt \(Self.hoursAndMinutes(average))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 110, alignment: .leading)

                Chart {
                    ForEach(nights) { night in
                        BarMark(x: .value("Natt", night.date, unit: .day), y: .value("Timmar", (night.value ?? 0) * grown),
                                width: .ratio(0.55))
                            .cornerRadius(6)
                            .foregroundStyle(LinearGradient(colors: ActivityPalette.sleep.reversed(), startPoint: .bottom, endPoint: .top))
                    }
                    RuleMark(y: .value("8 tim", 8))
                        .foregroundStyle(ActivityPalette.sleep[0].opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    }
                }
                .chartYAxis(.hidden)
                .chartYScale(domain: 0...10)
                .environment(\.locale, .swedish)
                .frame(height: 104)
            }
            .activityCard(glow: [ActivityPalette.sleep[1]])
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sömn senaste natten \(last.map(Self.hoursAndMinutes) ?? "saknas")")
    }

    // MARK: Measurements

    private struct MeasurementTile {
        let reading: HealthReading
        let colors: [Color]
        let ring: Double?
    }

    /// Every measurement not already shown above, with data; one without data stays in its history.
    /// Lung function is gathered in a card of its own below.
    private var measurementTiles: [MeasurementTile] {
        let order = ["respiratory-rate", "oxygen", "vo2-max", "weight", "temperature"]
        return order.compactMap { id in
            guard let reading = reading(id), reading.value != "—" else { return nil }
            let colors: [Color] = switch id {
            case "respiratory-rate", "oxygen": ActivityPalette.calm
            case "vo2-max": ActivityPalette.move
            default: ActivityPalette.body
            }
            let ring = id == "oxygen" ? health.metricHistory[id]?.first?.numericValue : nil
            return MeasurementTile(reading: reading, colors: colors, ring: ring)
        }
    }

    private func measurementTile(_ tile: MeasurementTile) -> some View {
        let reading = tile.reading
        return VStack(alignment: .leading, spacing: 6) {
            tileTitle(reading.title, symbol: reading.icon, color: tile.colors[0])
            HStack(alignment: .center) {
                valueLine(reading.value, unit: reading.unit)
                if let ring = tile.ring {
                    Spacer(minLength: 4)
                    ProgressRing(progress: ring, colors: tile.colors, grown: grown)
                        .frame(width: 34, height: 34)
                }
            }
            Spacer(minLength: 0)
            Sparkline(points: daily(reading.id, days: 14), colors: tile.colors, grown: grown)
                .frame(height: 48)
        }
        .activityTile()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reading.title) \(reading.value) \(reading.unit)")
    }

    /// The odd one out across the full width: the value on the left, its graph beside it.
    private func wideMeasurementTile(_ tile: MeasurementTile) -> some View {
        let reading = tile.reading
        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                tileTitle(reading.title, symbol: reading.icon, color: tile.colors[0])
                valueLine(reading.value, unit: reading.unit)
            }
            .frame(minWidth: 130, alignment: .leading)
            Sparkline(points: daily(reading.id, days: 14), colors: tile.colors, grown: grown)
                .frame(height: 64)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.white)
                .shadow(color: Color(red: 0.16, green: 0.18, blue: 0.40).opacity(0.06), radius: 12, y: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reading.title) \(reading.value) \(reading.unit)")
    }

    private var lungReadings: [HealthReading] {
        ["fev1", "fvc", "fev1-fvc", "pef"].compactMap { id in reading(id).flatMap { $0.value == "—" ? nil : $0 } }
    }

    /// FEV₁, FVC, their ratio and PEF together: one card, four small graphs, each opening its own history.
    private var lungCard: some View {
        let colors = ActivityPalette.lungs
        return VStack(alignment: .leading, spacing: 12) {
            tileTitle("Lungfunktion", symbol: "lungs.fill", color: colors[0])
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(lungReadings) { reading in
                    link(reading) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reading.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(reading.value)
                                    .font(.system(.title3, design: .rounded, weight: .bold))
                                    .monospacedDigit()
                                Text(reading.unit)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            Sparkline(points: daily(reading.id, days: 14), colors: colors, grown: grown)
                                .frame(height: 30)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(colors[0].opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(reading.title) \(reading.value) \(reading.unit)")
                    }
                }
            }
        }
        .activityCard(glow: [colors[1]])
    }

    // MARK: Training

    private var trainingCard: some View {
        let week = (0..<7).map { offset -> ActivityDay in
            let day = calendar.date(byAdding: .day, value: offset - 6, to: calendar.startOfDay(for: .now)) ?? .now
            let minutes = health.workouts.filter { $0.start.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
                .compactMap(\.minutes).reduce(0, +)
            return ActivityDay(date: day, value: minutes > 0 ? minutes : nil)
        }
        let total = week.compactMap(\.value).reduce(0, +)
        let sessions = health.workouts.filter { workout in
            workout.start.map { $0 >= week[0].date } ?? false
        }.count

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Self.hoursAndMinutes(total / 60))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("7 dagar")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if sessions > 0 {
                    Text("\(sessions) pass")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ActivityPalette.training[0])
                        .padding(.vertical, 4)
                        .padding(.horizontal, 9)
                        .background(ActivityPalette.training[0].opacity(0.12), in: Capsule())
                }
            }

            Chart(week) { day in
                BarMark(x: .value("Dag", day.date, unit: .day), y: .value("Minuter", (day.value ?? 0) * grown), width: .ratio(0.55))
                    .cornerRadius(6)
                    .foregroundStyle(LinearGradient(colors: ActivityPalette.training.reversed(), startPoint: .bottom, endPoint: .top))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...max(60, (week.compactMap(\.value).max() ?? 0) * 1.1))
            .environment(\.locale, .swedish)
            .frame(height: 96)
            .accessibilityLabel("Träning senaste 7 dagarna, \(Self.hoursAndMinutes(total / 60))")

            VStack(spacing: 0) {
                ForEach(Array(health.workouts.prefix(4).enumerated()), id: \.element.id) { index, workout in
                    if index > 0 { Divider().padding(.leading, 52) }
                    workoutRow(workout)
                }
            }
        }
        .activityCard(glow: [ActivityPalette.training[0]])
    }

    private func workoutRow(_ workout: WorkoutReading) -> some View {
        HStack(spacing: 12) {
            Image(systemName: workout.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(LinearGradient(colors: ActivityPalette.workout(workout.symbol),
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(workout.title)
                    .font(.subheadline.weight(.semibold))
                if let start = workout.start {
                    Text(relativeDay(start))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                if let minutes = workout.minutes {
                    Text("\(Int(minutes.rounded())) min")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                if let kilometers = workout.kilometers {
                    Text("\(kilometers.formatted(.number.precision(.fractionLength(1)).locale(.swedish))) km")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    // MARK: Pieces

    private func tileTitle(_ title: String, symbol: String, color: Color) -> some View {
        Label {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(color)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
    }

    private func valueLine(_ value: String?, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value ?? "—")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(unit)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    /// A tap opens the measurement's full history, when there is one.
    @ViewBuilder
    private func link<Label: View>(_ reading: HealthReading?, @ViewBuilder label: () -> Label) -> some View {
        if let reading {
            NavigationLink {
                history(reading)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                label()
            }
            .buttonStyle(ActivityPressStyle())
        } else {
            label()
        }
    }

    // MARK: Data

    private func reading(_ id: String) -> HealthReading? {
        health.readings.first { $0.id == id }
    }

    /// Every measurement of a kind as a date and a number, newest first.
    private func samples(_ id: String) -> [ActivityDay] {
        if id == "steps" {
            return health.stepHistory.map { ActivityDay(date: $0.date, value: $0.count) }
        }
        return (health.metricHistory[id] ?? []).compactMap { entry in
            entry.numericValue.map { ActivityDay(date: entry.date, value: $0) }
        }
    }

    /// One value per day for `days` days ending `endingDaysAgo` days before today, oldest first: the day's sum for
    /// the daily totals, the day's average for single measurements, nil where nothing was measured.
    private func daily(_ id: String, days: Int, endingDaysAgo: Int = 0) -> [ActivityDay] {
        let all = samples(id)
        let today = calendar.startOfDay(for: .now)
        let summed = ActivityMetric.allCases.contains { $0.key == id }
        return (0..<days).map { index in
            let day = calendar.date(byAdding: .day, value: index - (days - 1) - endingDaysAgo, to: today) ?? today
            let values = all.filter { calendar.isDate($0.date, inSameDayAs: day) }.compactMap { $0.value }
            guard !values.isEmpty else { return ActivityDay(date: day, value: nil) }
            let total = values.reduce(0, +)
            return ActivityDay(date: day, value: summed ? total : total / Double(values.count))
        }
    }

    private func today(_ id: String) -> Double? {
        daily(id, days: 1).first?.value
    }

    private func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private func relativeDay(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "I dag" }
        if calendar.isDateInYesterday(date) { return "I går" }
        return date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(.swedish)).capitalizedFirst
    }

    /// "7 t 42 min".
    static func hoursAndMinutes(_ hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        return minutes >= 60 ? "\(minutes / 60) t \(minutes % 60) min" : "\(minutes) min"
    }
}

// MARK: - Metrics and colours

private enum ActivityMetric: String, CaseIterable, Identifiable {
    case steps, energy, distance, flights

    var id: Self { self }

    var key: String {
        switch self {
        case .steps: "steps"
        case .energy: "active-energy"
        case .distance: "distance"
        case .flights: "flights"
        }
    }

    var title: String {
        switch self {
        case .steps: "Steg"
        case .energy: "Energi"
        case .distance: "Distans"
        case .flights: "Trappor"
        }
    }

    var unit: String {
        switch self {
        case .steps: "steg"
        case .energy: "kcal"
        case .distance: "km"
        case .flights: "vån."
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .energy: "flame.fill"
        case .distance: "location.fill"
        case .flights: "figure.stairs"
        }
    }

    /// Everyday goals, until the patient can set their own.
    var goal: Double {
        switch self {
        case .steps: 10_000
        case .energy: 500
        case .distance: 8
        case .flights: 10
        }
    }

    var colors: [Color] {
        switch self {
        case .steps: ActivityPalette.steps
        case .energy: ActivityPalette.energy
        case .distance: ActivityPalette.move
        case .flights: ActivityPalette.climb
        }
    }

    func format(_ value: Double) -> String {
        switch self {
        case .distance: value.formatted(.number.precision(.fractionLength(1)).locale(.swedish))
        default: Int(value.rounded()).formatted(.number.locale(.swedish))
        }
    }
}

private enum ActivityPalette {
    static let steps = [Color(red: 0.16, green: 0.45, blue: 1.0), Color(red: 0.22, green: 0.80, blue: 1.0)]
    static let energy = [Color(red: 1.0, green: 0.42, blue: 0.20), Color(red: 1.0, green: 0.22, blue: 0.52)]
    static let move = [Color(red: 0.10, green: 0.74, blue: 0.46), Color(red: 0.56, green: 0.88, blue: 0.30)]
    static let climb = [Color(red: 0.55, green: 0.30, blue: 1.0), Color(red: 0.86, green: 0.42, blue: 1.0)]
    static let pulse = [Color(red: 0.96, green: 0.22, blue: 0.40), Color(red: 1.0, green: 0.48, blue: 0.48)]
    static let calm = [Color(red: 0.0, green: 0.66, blue: 0.68), Color(red: 0.30, green: 0.86, blue: 0.80)]
    static let sleep = [Color(red: 0.36, green: 0.32, blue: 0.95), Color(red: 0.68, green: 0.46, blue: 1.0)]
    static let body = [Color(red: 0.73, green: 0.20, blue: 0.47), Color(red: 0.98, green: 0.46, blue: 0.62)]
    static let lungs = [Color(red: 0.18, green: 0.48, blue: 0.86), Color(red: 0.40, green: 0.72, blue: 0.98)]
    static let training = [Color(red: 1.0, green: 0.52, blue: 0.12), Color(red: 1.0, green: 0.30, blue: 0.30)]

    /// Each kind of workout its own colour, so the list reads at a glance.
    static func workout(_ symbol: String) -> [Color] {
        switch symbol {
        case "figure.run": training
        case "figure.walk", "figure.hiking": move
        case "figure.outdoor.cycle": steps
        case "figure.pool.swim": calm
        case "figure.strengthtraining.traditional": climb
        default: energy
        }
    }
}

private struct ActivityDay: Identifiable {
    let date: Date
    let value: Double?
    var id: Date { date }
}

private extension Locale {
    static let swedish = Locale(identifier: "sv_SE")
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Drawn pieces

/// Concentric rings, one per goal, filling clockwise from the top; a ring past its goal keeps a soft glow.
private struct ActivityRings: View {
    let progress: [Double]
    let gradients: [[Color]]
    let grown: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = side * 0.11
            ZStack {
                ForEach(progress.indices, id: \.self) { index in
                    let inset = CGFloat(index) * (line + 4)
                    let colors = gradients[index]
                    let fill = min(progress[index], 1) * grown
                    Circle()
                        .stroke(colors[0].opacity(0.13), lineWidth: line)
                        .padding(inset + line / 2)
                    Circle()
                        .trim(from: 0, to: max(fill, 0.001))
                        .stroke(AngularGradient(colors: colors + [colors[0]], center: .center,
                                                startAngle: .degrees(0), endAngle: .degrees(360 * max(fill, 0.05))),
                                style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(inset + line / 2)
                        .shadow(color: colors[1].opacity(progress[index] >= 1 ? 0.55 : 0.2), radius: progress[index] >= 1 ? 6 : 3)
                }
            }
            .frame(width: side, height: side)
        }
    }
}

/// A small ring for a share, such as oxygen saturation.
private struct ProgressRing: View {
    let progress: Double
    let colors: [Color]
    let grown: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(colors[0].opacity(0.14), lineWidth: 5)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1) * grown)
                .stroke(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityHidden(true)
    }
}

/// The pulse on a half dial from 40 to 180 beats a minute: calm blue, everyday green, effort orange, hard red.
private struct PulseGauge: View, Animatable {
    let value: Double?
    var grown: CGFloat

    /// Redrawn every frame as it grows, so the marker travels along the arc and not across it.
    var animatableData: CGFloat {
        get { grown }
        set { grown = newValue }
    }

    private let range = 40.0...180.0
    private let zones: [(ClosedRange<Double>, Color)] = [
        (40...90, Color(red: 0.30, green: 0.62, blue: 1.0)),
        (90...120, Color(red: 0.20, green: 0.78, blue: 0.45)),
        (120...150, Color(red: 1.0, green: 0.60, blue: 0.16)),
        (150...180, Color(red: 0.96, green: 0.24, blue: 0.30))
    ]

    private func share(_ bpm: Double) -> Double {
        (min(max(bpm, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)
    }

    var body: some View {
        GeometryReader { proxy in
            let line: CGFloat = 9
            let radius = min(proxy.size.width / 2, proxy.size.height) - line / 2
            let center = CGPoint(x: proxy.size.width / 2, y: radius + line / 2)
            ZStack {
                ForEach(zones.indices, id: \.self) { index in
                    let zone = zones[index]
                    Circle()
                        .trim(from: share(zone.0.lowerBound) / 2 + 0.004, to: share(zone.0.upperBound) / 2 - 0.004)
                        .stroke(zone.1, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(180))
                        .frame(width: radius * 2, height: radius * 2)
                        .position(center)
                }
                if let value {
                    let angle = Angle.degrees(180 + 180 * share(range.lowerBound + (value - range.lowerBound) * grown))
                    Circle()
                        .fill(.white)
                        .overlay { Circle().strokeBorder(Color.primary.opacity(0.75), lineWidth: 3) }
                        .frame(width: 15, height: 15)
                        .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                        .position(x: center.x + radius * cos(angle.radians), y: center.y + radius * sin(angle.radians))
                }
                VStack(spacing: -2) {
                    Text(value.map { Int($0.rounded()).formatted() } ?? "—")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("bpm")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .position(x: center.x, y: center.y - radius * 0.32)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The trend of the last days as a soft line over a fading area; the newest value marked.
private struct Sparkline: View {
    let points: [ActivityDay]
    let colors: [Color]
    let grown: CGFloat

    var body: some View {
        let measured = points.filter { $0.value != nil }
        let values = measured.compactMap { $0.value }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = max((high - low) * 0.25, abs(high) * 0.02, 0.01)
        let base = low - pad
        Group {
            if measured.count >= 2 {
                Chart {
                    ForEach(measured) { day in
                        let value = base + ((day.value ?? base) - base) * grown
                        AreaMark(x: .value("Dag", day.date), yStart: .value("Bas", base), yEnd: .value("Värde", value))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(LinearGradient(colors: [colors[1].opacity(0.32), colors[1].opacity(0)],
                                                            startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Dag", day.date), y: .value("Värde", value))
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round))
                            .foregroundStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    }
                    if let last = measured.last, let lastValue = last.value {
                        PointMark(x: .value("Dag", last.date), y: .value("Värde", base + (lastValue - base) * grown))
                            .symbolSize(36)
                            .foregroundStyle(colors[0])
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: base...(high + pad))
            } else {
                Capsule()
                    .fill(colors[0].opacity(0.12))
                    .frame(height: 3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Up or down against the week before.
private struct ChangeBadge: View {
    let percent: Double

    var body: some View {
        let up = percent >= 0
        Label("\(abs(Int(percent.rounded()))) %", systemImage: up ? "arrow.up.right" : "arrow.down.right")
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(up ? Color(red: 0.08, green: 0.60, blue: 0.36) : Color(red: 0.85, green: 0.32, blue: 0.20))
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background((up ? Color.green : Color.orange).opacity(0.12), in: Capsule())
            .accessibilityLabel("\(up ? "Upp" : "Ner") \(abs(Int(percent.rounded()))) procent mot veckan innan")
    }
}

/// A light page with a little colour at the top, so it does not read as grey.
private struct ActivityBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.962, green: 0.968, blue: 0.984)
            RadialGradient(colors: [ActivityPalette.steps[1].opacity(0.16), .clear],
                           center: UnitPoint(x: 0.05, y: 0), startRadius: 0, endRadius: 380)
            RadialGradient(colors: [ActivityPalette.energy[1].opacity(0.12), .clear],
                           center: UnitPoint(x: 1, y: 0.08), startRadius: 0, endRadius: 360)
        }
        .ignoresSafeArea()
    }
}

private struct ActivityPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

private extension View {
    /// A white card with soft depth, and an optional faint glow of colour in a corner.
    func activityCard(glow: [Color] = []) -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(.white)
                    .overlay {
                        ZStack {
                            ForEach(glow.indices, id: \.self) { index in
                                RadialGradient(colors: [glow[index].opacity(0.10), .clear],
                                               center: index == 0 ? .topTrailing : .bottomLeading,
                                               startRadius: 0, endRadius: 220)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    .shadow(color: Color(red: 0.16, green: 0.18, blue: 0.40).opacity(0.07), radius: 16, y: 6)
            }
    }

    /// A tile in a two-column grid: same card, a little tighter. It grows to the height of its neighbour.
    func activityTile() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, minHeight: 140, maxHeight: .infinity, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.white)
                    .shadow(color: Color(red: 0.16, green: 0.18, blue: 0.40).opacity(0.06), radius: 12, y: 5)
            }
    }
}
