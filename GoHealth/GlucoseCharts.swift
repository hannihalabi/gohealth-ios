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

/**
 The last day as a line over the target range, with the meals along the top. Dragging shows the value at a time.
 When the chart appears a pen draws the line in from the left; the target range, the axes and the meals stay still.
 */
struct GlucoseDayChart: View {
    let readings: [GlucoseReading]
    let meals: [Meal]
    let start: Date
    let end: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Date?
    /// How much of the line is drawn, from 0 to 1.
    @State private var drawn: CGFloat = 0

    var body: some View {
        let top = max(11, (readings.map(\.mmol).max() ?? 8) + 1.2)
        let selected = selection.flatMap { time in readings.min { abs($0.date.timeIntervalSince(time)) < abs($1.date.timeIntervalSince(time)) } }
        Chart {
            RectangleMark(xStart: .value("Från", start), xEnd: .value("Till", end),
                          yStart: .value("Låg", GlucoseBand.lowLimit), yEnd: .value("Hög", GlucoseBand.highLimit))
                .foregroundStyle(GlucosePalette.range)
            RectangleMark(xStart: .value("Från", start), xEnd: .value("Till", end),
                          yStart: .value("Låg", GlucoseBand.lowLimit), yEnd: .value("Snäv", GlucoseBand.tightHigh))
                .foregroundStyle(GlucosePalette.tight)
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
        // The line on its own layer over the plot area, so only the line is uncovered while the pen draws it.
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame {
                    let frame = geometry[plot]
                    let path = readings.compactMap { reading -> CGPoint? in
                        guard let x = proxy.position(forX: reading.date), let y = proxy.position(forY: reading.mmol)
                        else { return nil }
                        return CGPoint(x: x, y: y)
                    }
                    ZStack(alignment: .topLeading) {
                        trace(top: top, selected: selected)
                            .mask { GlucoseLineReveal(drawn: drawn) }
                        GlucosePenTip(drawn: drawn, path: path, width: frame.width)
                    }
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .allowsHitTesting(false)
                }
            }
        }
        .onAppear {
            guard drawn < 1 else { return }
            if reduceMotion {
                drawn = 1
            } else {
                withAnimation(.easeInOut(duration: 1.6).delay(0.8)) { drawn = 1 }
            }
        }
        .accessibilityLabel("Blodsockret de senaste 24 timmarna")
    }

    /// The line and the readings outside the range, on the same scales as the chart under them.
    private func trace(top: Double, selected: GlucoseReading?) -> some View {
        Chart {
            ForEach(glucoseSegments(readings), id: \.reading.date) { point in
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
            if let selected {
                PointMark(x: .value("Vald", selected.date), y: .value("mmol/L", selected.mmol))
                    .foregroundStyle(GlucosePalette.value(selected.mmol))
                    .symbolSize(60)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 2...top)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

/// Uncovers the day's line from the left up to the pen, with a sharp edge so the line looks drawn by hand.
private struct GlucoseLineReveal: View {
    let drawn: CGFloat

    /// The dots and the line's round ends reach a little past the plot area.
    static let slack: CGFloat = 12

    /// Where the pen is: just left of the plot before it starts, just right of it when the line is drawn.
    static func tip(_ drawn: CGFloat, width: CGFloat) -> CGFloat {
        drawn * (width + 2 * slack) - slack
    }

    var body: some View {
        GeometryReader { geometry in
            let span = geometry.size.width + 2 * Self.slack
            Rectangle()
                .frame(width: span)
                .offset(x: Self.tip(drawn, width: geometry.size.width) - span)
        }
        .padding(.vertical, -Self.slack)
    }
}

/// The pen at the tip of the line while it draws: a small dot that follows the readings and lifts at the end.
private struct GlucosePenTip: View, Animatable {
    var drawn: CGFloat
    /// The readings in the plot area's coordinates, from left to right.
    let path: [CGPoint]
    /// The plot area's width.
    let width: CGFloat

    var animatableData: CGFloat {
        get { drawn }
        set { drawn = newValue }
    }

    var body: some View {
        if let first = path.first, let last = path.last {
            let x = min(max(GlucoseLineReveal.tip(drawn, width: width), first.x), last.x)
            Circle()
                .fill(GoalStyle.ink)
                .frame(width: 7, height: 7)
                .padding(1.5)
                .background(.white, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
                .position(x: x, y: Self.height(at: x, on: path))
                .opacity(Double(min(1, drawn / 0.02, (1 - drawn) / 0.05)))
                .accessibilityHidden(true)
        }
    }

    /// The line's height at x, between the two readings around it.
    static func height(at x: CGFloat, on path: [CGPoint]) -> CGFloat {
        var low = 0, high = path.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if path[middle].x <= x { low = middle } else { high = middle }
        }
        let a = path[low], b = path[high]
        guard b.x > a.x else { return a.y }
        return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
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

// MARK: - The key figures

/**
 The key figures as a wheel, like the vitamins and minerals: each wedge reaches the dashed ring when its target is met
 and the edge at one and a half times it, coloured by how close it is. The figure's name and value sit outside. A tap
 picks a figure; a tap in the middle lets go.
 */
struct TargetWheel<Center: View>: View, Animatable {
    let entries: [GlucoseTarget]
    @Binding var selection: String?
    var grown: CGFloat = 1
    @ViewBuilder var center: () -> Center

    var animatableData: CGFloat {
        get { grown }
        set { grown = newValue }
    }

    private let ceiling = GlucoseTarget.ceiling

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let outer = size / 2 - 40
            let inner = outer * 0.42
            let middle = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            ZStack {
                Canvas { context, _ in
                    draw(in: &context, middle: middle, inner: inner, outer: outer)
                }
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    let picked = selection == entry.id
                    let turn = angle(index) + step / 2
                    let side = outward(turn)
                    VStack(alignment: side.horizontal, spacing: 0) {
                        Text(entry.label)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(picked ? GoalStyle.ink : .secondary)
                        Text(entry.brief ?? entry.value)
                            .font(.system(size: 10, weight: picked ? .bold : .medium))
                            .monospacedDigit()
                            .foregroundStyle(KostPalette.status(entry.ratio))
                    }
                    .fixedSize()
                    // A zero-size frame at the rim: the label grows away from the wheel, so it never covers a wedge.
                    .frame(width: 0, height: 0, alignment: side)
                    .position(point(middle, radius: outer + 6, angle: turn))
                }
                center()
                    .frame(width: inner * 1.7)
                    .position(middle)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                select(at: tap.location, middle: middle, inner: inner, outer: outer)
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityRepresentation {
            VStack {
                ForEach(entries) { entry in
                    Button("\(entry.title): \(entry.value), mål \(entry.goal), \(entry.met ? "uppnått" : "inte uppnått")") {
                        selection = entry.id
                    }
                }
            }
        }
    }

    private var step: Double { 2 * .pi / Double(max(entries.count, 1)) }

    private func angle(_ index: Int) -> Double { -.pi / 2 + step * Double(index) }

    /// The edge of a label that touches the rim: leading on the right side, top at the bottom, and so on.
    private func outward(_ angle: Double) -> Alignment {
        let horizontal: HorizontalAlignment = cos(angle) > 0.3 ? .leading : cos(angle) < -0.3 ? .trailing : .center
        let vertical: VerticalAlignment = sin(angle) > 0.3 ? .top : sin(angle) < -0.3 ? .bottom : .center
        return Alignment(horizontal: horizontal, vertical: vertical)
    }

    private func point(_ middle: CGPoint, radius: CGFloat, angle: Double) -> CGPoint {
        CGPoint(x: middle.x + radius * cos(angle), y: middle.y + radius * sin(angle))
    }

    private func sector(_ middle: CGPoint, from inner: CGFloat, to outer: CGFloat, start: Double, end: Double) -> Path {
        Path { path in
            path.addArc(center: middle, radius: outer, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
            path.addArc(center: middle, radius: inner, startAngle: .radians(end), endAngle: .radians(start), clockwise: true)
            path.closeSubpath()
        }
    }

    private func draw(in context: inout GraphicsContext, middle: CGPoint, inner: CGFloat, outer: CGFloat) {
        let gap = 0.05
        for (index, entry) in entries.enumerated() {
            let start = angle(index) + gap / 2, end = angle(index) + step - gap / 2
            context.fill(sector(middle, from: inner, to: outer, start: start, end: end), with: .color(KostPalette.track))
            let reach = inner + (outer - inner) * CGFloat(min(entry.ratio, ceiling) / ceiling) * grown
            guard reach > inner + 0.5 else { continue }
            let faded = selection != nil && selection != entry.id
            context.fill(sector(middle, from: inner, to: reach, start: start, end: end),
                         with: .color(KostPalette.status(entry.ratio).opacity(faded ? 0.35 : 1)))
        }
        let full = inner + (outer - inner) / CGFloat(ceiling)
        context.stroke(Path(ellipseIn: CGRect(x: middle.x - full, y: middle.y - full, width: full * 2, height: full * 2)),
                       with: .color(GoalStyle.ink.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
        context.stroke(Path(ellipseIn: CGRect(x: middle.x - inner, y: middle.y - inner, width: inner * 2, height: inner * 2)),
                       with: .color(GoalStyle.hairline), lineWidth: 1)
    }

    private func select(at location: CGPoint, middle: CGPoint, inner: CGFloat, outer: CGFloat) {
        let dx = location.x - middle.x, dy = location.y - middle.y
        let distance = sqrt(dx * dx + dy * dy)
        guard distance >= inner, distance <= outer + 40, !entries.isEmpty else {
            selection = nil
            return
        }
        var turned = atan2(dy, dx) + .pi / 2
        if turned < 0 { turned += 2 * .pi }
        let id = entries[min(entries.count - 1, Int(turned / step))].id
        selection = selection == id ? nil : id
    }
}

/**
 A value on a scale with coloured zones: where it lies, and what is good. Optional capsules show a spread, such as the
 lowest to the highest value and one standard deviation around the mean.
 */
struct GlucoseScale: View {
    struct Zone {
        let from: Double
        let to: Double
        let color: Color
    }

    struct Marker {
        let value: Double
        var color: Color = GoalStyle.ink
        var size: CGFloat = 13
        /// Drawn above the track instead of a dot, as the moon for the night.
        var symbol: String? = nil
    }

    let range: ClosedRange<Double>
    var zones: [Zone] = []
    /// The whole spread: the zones inside it are drawn in full colour.
    var span: ClosedRange<Double>? = nil
    /// The usual spread, outlined.
    var band: ClosedRange<Double>? = nil
    var markers: [Marker] = []
    /// Labels under the track.
    var ticks: [(value: Double, label: String)] = []
    var grown: CGFloat = 1

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    strip(width, vivid: false)
                        .clipShape(Capsule())
                    if let span {
                        // The zones the values passed through light up; the rest of the scale stays faint.
                        strip(width, vivid: true)
                            .mask(alignment: .leading) {
                                Capsule()
                                    .frame(width: length(span, width), height: 8)
                                    .offset(x: x(span.lowerBound, width))
                            }
                    }
                    if let band {
                        Capsule()
                            .fill(.white.opacity(0.18))
                            .overlay { Capsule().strokeBorder(GoalStyle.ink.opacity(0.75), lineWidth: 1.5) }
                            .frame(width: length(band, width), height: 16)
                            .offset(x: x(band.lowerBound, width))
                    }
                    ForEach(Array(markers.enumerated()), id: \.offset) { _, marker in
                        if let symbol = marker.symbol {
                            Image(systemName: symbol)
                                .font(.system(size: marker.size, weight: .semibold))
                                .foregroundStyle(marker.color)
                                .frame(width: marker.size + 4, height: marker.size + 4)
                                .offset(x: x(marker.value, width) * grown - (marker.size + 4) / 2, y: -15)
                        } else {
                            Circle()
                                .fill(marker.color)
                                .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                                .frame(width: marker.size, height: marker.size)
                                .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
                                .offset(x: x(marker.value, width) * grown - marker.size / 2)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 18)
            if !ticks.isEmpty {
                GeometryReader { geometry in
                    ForEach(Array(ticks.enumerated()), id: \.offset) { _, tick in
                        Text(tick.label)
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .position(x: x(tick.value, geometry.size.width), y: 6)
                    }
                }
                .frame(height: 12)
            }
        }
        .accessibilityHidden(true)
    }

    private func strip(_ width: CGFloat, vivid: Bool) -> some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(vivid ? GoalStyle.ink.opacity(0.3) : KostPalette.track)
            ForEach(Array(zones.enumerated()), id: \.offset) { _, zone in
                Rectangle()
                    .fill(zone.color.opacity(vivid ? 0.85 : 0.22))
                    .frame(width: max(0, x(zone.to, width) - x(zone.from, width)))
                    .offset(x: x(zone.from, width))
            }
        }
        .frame(width: width, height: 8)
    }

    private func length(_ spread: ClosedRange<Double>, _ width: CGFloat) -> CGFloat {
        max(8, (x(spread.upperBound, width) - x(spread.lowerBound, width)) * grown)
    }

    private func x(_ value: Double, _ width: CGFloat) -> CGFloat {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        return width * CGFloat((clamped - range.lowerBound) / (range.upperBound - range.lowerBound))
    }
}
