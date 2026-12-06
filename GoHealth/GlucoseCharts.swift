import Charts
import SwiftUI

/// Blodsocker's colours: the consensus report's order from dark red for very low to orange for very high.
enum GlucosePalette {
    static func band(_ band: GlucoseBand) -> Color {
        switch band {
        case .veryLow: Color(red: 0.55, green: 0.10, blue: 0.14)
        case .low: KostPalette.poor
        case .inRange: KostPalette.good
        case .high: Color(red: 0.92, green: 0.68, blue: 0.20)
        case .veryHigh: Color(red: 0.86, green: 0.44, blue: 0.13)
        }
    }

    static func value(_ mmol: Double) -> Color { band(GlucoseBand.of(mmol)) }

    static func size(_ size: MealGlucoseResponse.Size) -> Color {
        switch size {
        case .small: KostPalette.good
        case .moderate: Color(red: 0.92, green: 0.68, blue: 0.20)
        case .large: Color(red: 0.86, green: 0.44, blue: 0.13)
        }
    }

    static let range = KostPalette.good.opacity(0.07)
    static let tight = KostPalette.good.opacity(0.07)
}

/// Readings cut where the sensor had no data, so a line does not bridge the gap.
func glucoseSegments(_ readings: [GlucoseReading]) -> [(id: Int, reading: GlucoseReading)] {
    var segment = 0
    var previous: Date?
    return readings.map { reading in
        if let previous, reading.date.timeIntervalSince(previous) > GlucoseLog.maxGap { segment += 1 }
        previous = reading.date
        return (segment, reading)
    }
}

// MARK: - The last 24 hours

/// The last day as a line over the target range, with the meals along the top. Dragging shows the value at a time.
struct GlucoseDayChart: View {
    let readings: [GlucoseReading]
    let meals: [Meal]
    let start: Date
    let end: Date

    @State private var selection: Date?

    var body: some View {
        let points = glucoseSegments(readings)
        let top = max(11, (readings.map(\.mmol).max() ?? 8) + 1.2)
        let selected = selection.flatMap { time in readings.min { abs($0.date.timeIntervalSince(time)) < abs($1.date.timeIntervalSince(time)) } }
        Chart {
            RectangleMark(xStart: .value("Från", start), xEnd: .value("Till", end),
                          yStart: .value("Låg", GlucoseBand.lowLimit), yEnd: .value("Hög", GlucoseBand.highLimit))
                .foregroundStyle(GlucosePalette.range)
            RectangleMark(xStart: .value("Från", start), xEnd: .value("Till", end),
                          yStart: .value("Låg", GlucoseBand.lowLimit), yEnd: .value("Snäv", GlucoseBand.tightHigh))
                .foregroundStyle(GlucosePalette.tight)
            ForEach(points, id: \.reading.date) { point in
                LineMark(x: .value("Tid", point.reading.date), y: .value("mmol/L", point.reading.mmol),
                         series: .value("Del", point.id))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(GoalStyle.ink)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            ForEach(readings.filter { GlucoseBand.of($0.mmol) != .inRange }, id: \.date) { reading in
                PointMark(x: .value("Tid", reading.date), y: .value("mmol/L", reading.mmol))
                    .foregroundStyle(GlucosePalette.value(reading.mmol))
                    .symbolSize(18)
            }
            ForEach(meals) { meal in
                PointMark(x: .value("Måltid", meal.date), y: .value("mmol/L", top - 0.5))
                    .symbol {
                        Image(systemName: meal.occasion.symbol)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 17, height: 17)
                            .background(KostPalette.occasion(meal.occasion), in: Circle())
                    }
            }
            if let selected {
                RuleMark(x: .value("Vald", selected.date))
                    .foregroundStyle(GoalStyle.ink.opacity(0.3))
                    .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text("\(glucoseNumber(selected.mmol)) mmol/L")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                            Text(selected.date.formatted(.dateTime.hour().minute().locale(kostLocale)))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
                    }
                PointMark(x: .value("Vald", selected.date), y: .value("mmol/L", selected.mmol))
                    .foregroundStyle(GlucosePalette.value(selected.mmol))
                    .symbolSize(60)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 2...top)
        .chartXSelection(value: $selection)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .omitted)).locale(kostLocale))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [3.9, 7.8, 10.0]) { value in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel {
                    if let mmol = value.as(Double.self) { Text(glucoseNumber(mmol)) }
                }
            }
        }
        .accessibilityLabel("Blodsockret de senaste 24 timmarna")
    }
}

// MARK: - The profile over the day

/// The ambulatory glucose profile: the median and the bands where half and nine tenths of the readings lie.
struct GlucoseProfileChart: View {
    let points: [GlucoseProfilePoint]

    var body: some View {
        let top = max(11, (points.map(\.p95).max() ?? 8) + 1)
        Chart {
            RectangleMark(xStart: .value("Från", 0), xEnd: .value("Till", 1440),
                          yStart: .value("Låg", GlucoseBand.lowLimit), yEnd: .value("Hög", GlucoseBand.highLimit))
                .foregroundStyle(GlucosePalette.range)
            ForEach(points) { point in
                AreaMark(x: .value("Tid", point.minute), yStart: .value("5 %", point.p5), yEnd: .value("95 %", point.p95),
                         series: .value("Band", "90"))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(GoalStyle.ink.opacity(0.1))
            }
            ForEach(points) { point in
                AreaMark(x: .value("Tid", point.minute), yStart: .value("25 %", point.p25), yEnd: .value("75 %", point.p75),
                         series: .value("Band", "50"))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(GoalStyle.ink.opacity(0.22))
            }
            ForEach(points) { point in
                LineMark(x: .value("Tid", point.minute), y: .value("Median", point.p50))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(GoalStyle.ink)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }
        .chartXScale(domain: 0...1440)
        .chartYScale(domain: 2...top)
        .chartXAxis {
            AxisMarks(values: [0, 360, 720, 1080, 1440]) { value in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel {
                    if let minute = value.as(Int.self) { Text(String(format: "%02d", minute / 60 % 24)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [3.9, 10.0]) { value in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel {
                    if let mmol = value.as(Double.self) { Text(glucoseNumber(mmol)) }
                }
            }
        }
        .accessibilityLabel("Dygnsprofil: blodsockrets median och spridning över dygnet")
    }
}

// MARK: - Day by day

/// Each day's lowest to highest value as a bar and its mean as a dot, over the target range.
struct GlucoseDaysChart: View {
    let days: [(day: Date, stats: GlucoseStats?)]

    var body: some View {
        let shown = days.compactMap { day in day.stats.map { (day: day.day, stats: $0) } }
        let top = max(11, (shown.map(\.stats.highest).max() ?? 8) + 1)
        Chart {
            if let first = days.first?.day, let last = days.last?.day {
                RectangleMark(xStart: .value("Från", first.addingTimeInterval(-43_200)),
                              xEnd: .value("Till", last.addingTimeInterval(43_200)),
                              yStart: .value("Låg", GlucoseBand.lowLimit), yEnd: .value("Hög", GlucoseBand.highLimit))
                    .foregroundStyle(GlucosePalette.range)
            }
            ForEach(shown, id: \.day) { item in
                BarMark(x: .value("Dag", item.day, unit: .day), yStart: .value("Lägst", item.stats.lowest),
                        yEnd: .value("Högst", item.stats.highest), width: .ratio(0.45))
                    .foregroundStyle(GoalStyle.ink.opacity(0.18))
                    .clipShape(Capsule())
                PointMark(x: .value("Dag", item.day, unit: .day), y: .value("Medel", item.stats.mean))
                    .foregroundStyle(GoalStyle.ink)
                    .symbolSize(28)
            }
        }
        .chartYScale(domain: 2...top)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                AxisValueLabel(format: .dateTime.day().locale(kostLocale), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [3.9, 10.0]) { value in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel {
                    if let mmol = value.as(Double.self) { Text(glucoseNumber(mmol)) }
                }
            }
        }
        .accessibilityLabel("Blodsockret dag för dag, lägsta till högsta värde och medelvärde")
    }
}

// MARK: - A meal's answer

/// A meal's answer as a small curve: the level before dashed, the top marked.
struct MealResponseSparkline: View {
    let response: MealGlucoseResponse

    var body: some View {
        Canvas { context, size in
            let curve = response.curve
            guard curve.count >= 2 else { return }
            let low = min(curve.map(\.mmol).min() ?? 4, response.baseline) - 0.3
            let high = max(curve.map(\.mmol).max() ?? 8, response.baseline + 1.5) + 0.2
            let first = curve.first?.minute ?? -20, last = max(curve.last?.minute ?? 180, first + 1)
            func point(_ minute: Double, _ mmol: Double) -> CGPoint {
                CGPoint(x: size.width * CGFloat((minute - first) / (last - first)),
                        y: size.height * CGFloat(1 - (mmol - low) / (high - low)))
            }
            let baseY = point(0, response.baseline).y
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: baseY)); $0.addLine(to: CGPoint(x: size.width, y: baseY)) },
                           with: .color(GoalStyle.ink.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            var line = Path()
            for (index, sample) in curve.enumerated() {
                let p = point(sample.minute, sample.mmol)
                if index == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            var fill = line
            fill.addLine(to: CGPoint(x: point(last, 0).x, y: size.height))
            fill.addLine(to: CGPoint(x: point(first, 0).x, y: size.height))
            fill.closeSubpath()
            let color = GlucosePalette.size(response.size)
            context.fill(fill, with: .linearGradient(Gradient(colors: [color.opacity(0.25), color.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            let top = point(response.minutesToPeak, response.peak)
            context.fill(Path(ellipseIn: CGRect(x: top.x - 2.5, y: top.y - 2.5, width: 5, height: 5)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

/// A meal's answer in full, for the meal's page: minutes after the meal on the x axis.
struct MealResponseChart: View {
    let response: MealGlucoseResponse

    var body: some View {
        let top = max(9, response.peak + 1)
        Chart {
            RectangleMark(xStart: .value("Från", response.curve.first?.minute ?? -20),
                          xEnd: .value("Till", response.curve.last?.minute ?? 180),
                          yStart: .value("Låg", GlucoseBand.lowLimit), yEnd: .value("Snäv", GlucoseBand.tightHigh))
                .foregroundStyle(GlucosePalette.tight)
            RuleMark(y: .value("Före", response.baseline))
                .foregroundStyle(GoalStyle.ink.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            RuleMark(x: .value("Måltid", 0))
                .foregroundStyle(GoalStyle.ink.opacity(0.25))
            ForEach(response.curve, id: \.minute) { sample in
                AreaMark(x: .value("Minuter", sample.minute), yStart: .value("Före", response.baseline),
                         yEnd: .value("mmol/L", max(response.baseline, sample.mmol)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(GlucosePalette.size(response.size).opacity(0.15))
            }
            ForEach(response.curve, id: \.minute) { sample in
                LineMark(x: .value("Minuter", sample.minute), y: .value("mmol/L", sample.mmol))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(GlucosePalette.size(response.size))
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
            PointMark(x: .value("Topp", response.minutesToPeak), y: .value("mmol/L", response.peak))
                .foregroundStyle(GlucosePalette.size(response.size))
                .annotation(position: .top, spacing: 4) {
                    Text("+\(glucoseNumber(response.rise))")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(GlucosePalette.size(response.size))
                }
        }
        .chartYScale(domain: 3...top)
        .chartXAxis {
            AxisMarks(values: [0, 60, 120, 180]) { value in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel {
                    if let minute = value.as(Int.self) { Text(minute == 0 ? "Måltid" : "\(minute) min") }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel {
                    if let mmol = value.as(Double.self) { Text(glucoseNumber(mmol)) }
                }
            }
        }
        .accessibilityLabel("Blodsockret efter måltiden: steg med \(glucoseNumber(response.rise)) mmol per liter till \(glucoseNumber(response.peak)) efter \(Int(response.minutesToPeak)) minuter")
    }
}

/// "1 tim 50 min"
func glucoseDuration(_ minutes: Double) -> String {
    let total = Int(minutes.rounded())
    if total < 60 { return "\(total) min" }
    return total % 60 == 0 ? "\(total / 60) tim" : "\(total / 60) tim \(total % 60) min"
}
