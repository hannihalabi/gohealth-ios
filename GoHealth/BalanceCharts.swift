import Charts
import SwiftUI

/// Aktivitet's colours: the goals' own, activity warm and recovery cool.
enum BalancePalette {
    static let steps = Color(red: 0.16, green: 0.40, blue: 0.80)
    static let energy = Color(red: 0.84, green: 0.40, blue: 0.16)
    static let distance = Color(red: 0.12, green: 0.54, blue: 0.40)
    static let training = Color(red: 0.62, green: 0.18, blue: 0.40)
    static let trainingLight = Color(red: 0.85, green: 0.42, blue: 0.62)
    static let sleep = Color(red: 0.25, green: 0.36, blue: 0.88)
    static let sleepLight = Color(red: 0.52, green: 0.68, blue: 1.0)

    static let activity = Color(red: 0.88, green: 0.42, blue: 0.16)
    static let recovery = Color(red: 0.0, green: 0.62, blue: 0.58)
    static let restingHeartRate = Color(red: 0.91, green: 0.22, blue: 0.43)

    /// The night's resting pulse in the blue of deep sleep, the day's in the pulse's red.
    static func pulse(_ kind: RestingPulse) -> Color {
        kind == .night ? Color(red: 0.29, green: 0.33, blue: 0.72) : restingHeartRate
    }

    static func signal(_ part: RecoveryScore.Part) -> Color {
        switch part {
        case .hrv: recovery
        case .restingHeartRate: restingHeartRate
        case .sleep: sleep
        }
    }

    static func band(_ band: IndexBand) -> Color {
        [KostPalette.poor, KostPalette.low, KostPalette.fair, KostPalette.good][band.rawValue]
    }

    /// Low to high recovery along the gauge.
    static let recoveryGradient = Gradient(stops: [
        .init(color: KostPalette.poor, location: 0), .init(color: KostPalette.low, location: 0.42),
        .init(color: KostPalette.fair, location: 0.66), .init(color: KostPalette.good, location: 1)
    ])

    /// The activity calendar's five steps, from orange for a low day through yellow to green for a high one; grey
    /// where nothing was measured.
    static func heat(_ value: Double?) -> Color {
        guard let value else { return Color.black.opacity(0.04) }
        switch value {
        case ..<40: return Color(red: 0.89, green: 0.47, blue: 0.16)
        case ..<55: return Color(red: 0.97, green: 0.71, blue: 0.45)
        case ..<70: return Color(red: 0.94, green: 0.87, blue: 0.58)
        case ..<85: return Color(red: 0.55, green: 0.77, blue: 0.48)
        default: return Color(red: 0.16, green: 0.55, blue: 0.36)
        }
    }

    /// The two ends of the scale are dark enough for white text.
    static func heatIsStrong(_ value: Double?) -> Bool {
        guard let value else { return false }
        return value < 40 || value >= 85
    }

    /// A value from each step, for the legend.
    static let heatSteps: [Double] = [30, 50, 62, 78, 92]
}

// MARK: - The gauge

/**
 An index as a 270° arc. Stacked arcs show what the index is made of, each part in its colour; one arc with a gradient
 shows where on the scale it lies. Ticks mark the bands at 40, 60 and 80. The centre gets the value as it grows, so
 the number counts up with the arc.
 */
struct IndexGauge<Center: View>: View, Animatable {
    struct Arc {
        let color: Color
        let value: Double
    }

    var arcs: [Arc]
    var gradient: Gradient? = nil
    var progress: CGFloat
    var lineWidth: CGFloat = 14
    @ViewBuilder var center: (Double) -> Center

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private let start = 135.0
    private let sweep = 270.0

    var body: some View {
        let total = arcs.reduce(0) { $0 + $1.value }
        Canvas { context, size in draw(in: &context, size: size) }
            .overlay { center(total * Double(progress)) }
            .aspectRatio(1, contentMode: .fit)
    }

    private func angle(_ value: Double) -> Angle { .degrees(start + sweep * min(max(value, 0), 100) / 100) }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) / 2 - lineWidth / 2 - 7
        func arc(_ from: Double, _ to: Double) -> Path {
            Path { $0.addArc(center: middle, radius: radius, startAngle: angle(from), endAngle: angle(to), clockwise: false) }
        }
        func point(_ value: Double, _ distance: CGFloat) -> CGPoint {
            let radians = angle(value).radians
            return CGPoint(x: middle.x + distance * cos(radians), y: middle.y + distance * sin(radians))
        }
        func dot(_ value: Double, _ diameter: CGFloat) -> Path {
            let center = point(value, radius)
            return Path(ellipseIn: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter))
        }

        context.stroke(arc(0, 100), with: .color(.black.opacity(0.06)),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        for mark in [40.0, 60, 80] {
            var tick = Path()
            tick.move(to: point(mark, radius + lineWidth / 2 + 2))
            tick.addLine(to: point(mark, radius + lineWidth / 2 + 6))
            context.stroke(tick, with: .color(GoalStyle.ink.opacity(0.28)), lineWidth: 1.2)
        }

        let reach = min(arcs.reduce(0) { $0 + $1.value } * Double(progress), 100)
        guard reach > 0.2 else { return }
        if let gradient {
            // The conic gradient goes round the whole circle; the gauge uses three quarters of it.
            let stops = gradient.stops.map { Gradient.Stop(color: $0.color, location: $0.location * sweep / 360) }
            let shading = GraphicsContext.Shading.conicGradient(Gradient(stops: stops), center: middle,
                                                                angle: .degrees(start))
            // Square ends and own caps: a round cap at the start would pick up the gradient's far end.
            context.stroke(arc(0, reach), with: shading, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            if let first = gradient.stops.first?.color { context.fill(dot(0, lineWidth), with: .color(first)) }
            context.fill(dot(reach, lineWidth), with: shading)
        } else {
            var from = 0.0
            var startColor: Color?, endColor: Color?
            for part in arcs where part.value > 0 {
                let to = min(from + part.value, reach)
                guard to > from else { break }
                context.stroke(arc(from, to), with: .color(part.color),
                               style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                startColor = startColor ?? part.color
                endColor = part.color
                from += part.value
                // A hairline between two parts.
                if from < reach {
                    var gap = Path()
                    gap.move(to: point(from, radius - lineWidth / 2 - 1))
                    gap.addLine(to: point(from, radius + lineWidth / 2 + 1))
                    context.stroke(gap, with: .color(.white), lineWidth: 2)
                }
                if from >= reach { break }
            }
            if let startColor { context.fill(dot(0, lineWidth), with: .color(startColor)) }
            if let endColor { context.fill(dot(reach, lineWidth), with: .color(endColor)) }
        }
        // Where it stands: a white knob at the end.
        context.fill(dot(reach, lineWidth * 0.42), with: .color(.white))
    }
}

/// A gauge that sweeps up from nothing when it appears.
struct RisingGauge<Center: View>: View {
    var arcs: [IndexGauge<Center>.Arc]
    var gradient: Gradient? = nil
    var lineWidth: CGFloat = 14
    @ViewBuilder var center: (Double) -> Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFrontTab) private var isFrontTab
    @State private var progress: CGFloat = 0

    var body: some View {
        IndexGauge(arcs: arcs, gradient: gradient, progress: progress, lineWidth: lineWidth, center: center)
            .onAppear { if isFrontTab { rise() } }
            // Rises again each time its tab comes to the front.
            .onChange(of: isFrontTab) { _, isFront in if isFront { rise() } else if !reduceMotion { progress = 0 } }
    }

    private func rise() {
        if reduceMotion { progress = 1 } else { withAnimation(.easeOut(duration: 1.1)) { progress = 1 } }
    }
}

/// A curve through the points, Catmull-Rom as cubic Béziers, so a mean bends smoothly between days.
func smooth(_ points: [CGPoint]) -> Path {
    Path { path in
        guard let first = points.first else { return }
        path.move(to: first)
        for index in 1..<points.count {
            let p0 = points[max(index - 2, 0)], p1 = points[index - 1]
            let p2 = points[index], p3 = points[min(index + 1, points.count - 1)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
    }
}

/// A share of a goal as a bar that fills up when it appears, together with the gauge.
struct RisingBar: View {
    /// 0 to 1.
    let share: Double
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: geometry.size.width * share * progress)
            }
        }
        .frame(height: 6)
        .onAppear {
            if reduceMotion { progress = 1 } else { withAnimation(.easeOut(duration: 1.1)) { progress = 1 } }
        }
    }
}

// MARK: - The calendar

/// A month as squares in their weeks, from Monday, each coloured by the day's index, or on Sömn by the night's score;
/// today outlined and the days still to come only drawn. A tap picks a day.
struct ScoreCalendar: View {
    struct Day: Identifiable {
        let date: Date
        let index: Double?
        var isFuture = false
        /// What VoiceOver says for a day without an index.
        var missing = "ingen mätning"
        var id: Date { date }
    }

    let days: [Day]
    let today: Date
    /// What the number is, for VoiceOver.
    let measure: String
    @Binding var selection: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        let calendar = Calendar.current
        let weeks = BalanceLog.weeks(days.map(\.date), calendar: calendar)
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                ForEach(Array(["M", "T", "O", "T", "F", "L", "S"].enumerated()), id: \.offset) { _, letter in
                    Text(letter)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(weeks.indices, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(0..<7, id: \.self) { column in
                        if let date = weeks[row][column], let day = byDate[date] {
                            cell(day, order: row * 7 + column, isToday: calendar.isDate(date, inSameDayAs: today),
                                 dayNumber: calendar.component(.day, from: date))
                        } else {
                            Color.clear.frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
        }
        .onAppear {
            if reduceMotion { shown = true } else { DispatchQueue.main.async { shown = true } }
        }
    }

    private func cell(_ day: Day, order: Int, isToday: Bool, dayNumber: Int) -> some View {
        let strong = BalancePalette.heatIsStrong(day.index)
        let picked = selection == day.date
        let numberStyle: AnyShapeStyle = strong ? AnyShapeStyle(.white.opacity(0.8))
            : day.isFuture ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary)
        let name = day.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "sv_SE")))
        let status = day.isFuture ? "kommande dag"
            : day.index.map { "\(measure) \(Int($0.rounded()))" } ?? day.missing
        return Button {
            withAnimation(.easeOut(duration: 0.18)) { selection = picked ? nil : day.date }
        } label: {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(day.isFuture ? Color.clear : BalancePalette.heat(day.index))
                .overlay {
                    if day.isFuture {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                    }
                }
                .overlay(alignment: .topLeading) {
                    Text("\(dayNumber)")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(numberStyle)
                        .padding(.leading, 4)
                        .padding(.top, 3)
                }
                .overlay {
                    if let index = day.index {
                        Text("\(Int(index.rounded()))")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(strong ? .white : GoalStyle.ink)
                            .padding(.top, 5)
                    }
                }
                .overlay {
                    if isToday || picked {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(GoalStyle.ink, lineWidth: picked ? 2 : 1.2)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .scaleEffect(shown ? 1 : 0.4)
                .opacity(shown ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.72)
                            .delay(Double(order) * 0.012), value: shown)
        }
        .buttonStyle(.plain)
        .disabled(day.isFuture)
        .accessibilityLabel("\(name): \(status)")
    }
}

// MARK: - The year

/**
 A year as a wheel, in the shape of the nutrients on Intag: a wedge for each month from January at the top, filled to
 the month's index in the calendar's colours, with a dashed ring where green begins. A chosen month splits into the goals
 it is made of and the others step back; a tap in the middle lets go. The wedges fill one after another when the wheel
 comes into view. The activity on Fysisk aktivitet and the nights on Sömn.
 */
struct YearWheel: View {
    struct Month: Identifiable {
        /// 1 for January to 12.
        let number: Int
        let start: Date
        /// 0 to 100; nil without a measurement, as for the months to come.
        let total: Double?
        /// The days or nights in green.
        let green: Int
        /// The points from each goal, from the middle and out; together the total.
        let slices: [(points: Double, color: Color)]
        var id: Int { number }
    }

    let year: Int
    let months: [Month]
    let total: Double?
    let green: Int
    /// "dagar" or "nätter".
    let unit: String
    /// Where green begins.
    let limit: Double
    @Binding var selection: Int?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFrontTab) private var isFrontTab
    @State private var inSight = false
    @State private var filled = false

    private static var swedish: Locale { Locale(identifier: "sv_SE") }
    private var chosen: Month? { months.first { $0.number == selection } }

    var body: some View {
        GeometryReader { geometry in
            let wheel = Wheel(size: geometry.size)
            ZStack {
                ForEach(months) { month in wedge(month) }
                Circle()
                    .stroke(GoalStyle.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                    .frame(width: wheel.radius(limit / 100) * 2, height: wheel.radius(limit / 100) * 2)
                    .position(wheel.middle)
                ForEach(months) { month in
                    Text(month.start.formatted(.dateTime.month(.abbreviated).locale(Self.swedish)).prefix(3))
                        .font(.system(size: 10, weight: selection == month.number ? .bold : .medium))
                        .foregroundStyle(selection == month.number ? AnyShapeStyle(GoalStyle.ink)
                                         : month.total == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                        .position(wheel.label(month.number))
                }
                center
                    .frame(width: wheel.inner * 1.72)
                    .onScreen($inSight)
                    .position(wheel.middle)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                let number = wheel.month(at: tap.location)
                let measured = months.contains { $0.number == number && $0.total != nil }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    selection = measured && number != selection ? number : nil
                }
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: inSight, initial: true) { _, seen in if seen { filled = true } }
        // Empty again behind another tab, to fill when it comes back.
        .onChange(of: isFrontTab) { _, isFront in if !isFront && !reduceMotion { filled = false } }
        .accessibilityRepresentation {
            VStack {
                Text(summary(String(year), total, green))
                ForEach(months.filter { $0.total != nil }) { month in
                    Button(summary(name(month), month.total, month.green)) {
                        selection = selection == month.number ? nil : month.number
                    }
                    .accessibilityAddTraits(selection == month.number ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder
    private func wedge(_ month: Month) -> some View {
        let isChosen = selection == month.number
        Wedge(month: month.number, from: 0, to: 1)
            .fill(KostPalette.track)
        if let total = month.total {
            ZStack {
                Wedge(month: month.number, from: 0, to: filled ? total / 100 : 0)
                    .fill(BalancePalette.heat(total))
                    .animation(reduceMotion || !filled ? nil : .easeOut(duration: 0.6).delay(Double(month.number - 1) * 0.06),
                               value: filled)
                    .opacity(isChosen ? 0 : 1)
                if isChosen {
                    ForEach(Array(slices(month).enumerated()), id: \.offset) { _, slice in
                        Wedge(month: month.number, from: slice.from, to: slice.to)
                            .fill(slice.color)
                    }
                    .transition(.opacity)
                }
            }
            .opacity(selection == nil || isChosen ? 1 : 0.28)
        }
    }

    /// The month's points from each goal, stacked from the middle with a hairline between.
    private func slices(_ month: Month) -> [(from: Double, to: Double, color: Color)] {
        var from = 0.0
        return month.slices.map { points, color in
            let to = from + points / 100
            defer { from = to }
            return (from: from == 0 ? 0 : from + 0.008, to: to, color: color)
        }
    }

    private var center: some View {
        let shown = selection == nil ? total : chosen?.total
        return VStack(spacing: 0) {
            Text(chosen.map(name) ?? String(year))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(shown.map { "\(Int($0.rounded()))" } ?? "–")
                .font(.system(size: 38, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text("\(chosen?.green ?? green) \(unit) i grönt")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func name(_ month: Month) -> String {
        let name = month.start.formatted(.dateTime.month(.wide).locale(Self.swedish))
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    private func summary(_ name: String, _ total: Double?, _ green: Int) -> String {
        total.map { "\(name): snitt \(Int($0.rounded())) av 100, \(green) \(unit) i grönt" } ?? "\(name): ingen mätning"
    }

    /// The wheel's measures in a square.
    struct Wheel {
        let middle: CGPoint
        let outer: CGFloat
        var inner: CGFloat { outer * 0.45 }

        init(size: CGSize) {
            middle = CGPoint(x: size.width / 2, y: size.height / 2)
            outer = max(min(size.width, size.height) / 2 - 20, 1)
        }

        /// The distance from the middle for a share of the way, 0 to 1.
        func radius(_ share: Double) -> CGFloat { inner + (outer - inner) * CGFloat(min(max(share, 0), 1)) }

        func label(_ month: Int) -> CGPoint {
            let angle = (Double(month) - 0.5) / 12 * 2 * .pi
            return CGPoint(x: middle.x + (outer + 12) * sin(angle), y: middle.y - (outer + 12) * cos(angle))
        }

        /// The month under a point, clockwise from the top; nil in the middle and outside the labels.
        func month(at point: CGPoint) -> Int? {
            let dx = point.x - middle.x, dy = point.y - middle.y, distance = hypot(dx, dy)
            guard distance >= inner, distance <= outer + 24 else { return nil }
            let turn = atan2(dx, -dy) / (2 * .pi)
            return min(Int((turn < 0 ? turn + 1 : turn) * 12), 11) + 1
        }
    }

    /// A month's piece of the ring, from one share of the way out to another, with an even gap to the next month.
    private struct Wedge: Shape {
        let month: Int
        var from: Double
        var to: Double

        var animatableData: AnimatablePair<Double, Double> {
            get { AnimatablePair(from, to) }
            set { from = newValue.first; to = newValue.second }
        }

        func path(in rect: CGRect) -> Path {
            let wheel = Wheel(size: rect.size)
            let near = wheel.radius(from), far = wheel.radius(to)
            guard far > near + 0.3 else { return Path() }
            let start = Double(month - 1) / 12 * 2 * .pi - .pi / 2, end = Double(month) / 12 * 2 * .pi - .pi / 2
            let half = 1.75
            var path = Path()
            path.addArc(center: wheel.middle, radius: far, startAngle: .radians(start + half / far), endAngle: .radians(end - half / far), clockwise: false)
            path.addArc(center: wheel.middle, radius: near, startAngle: .radians(end - half / near), endAngle: .radians(start + half / near), clockwise: true)
            path.closeSubpath()
            return path
        }
    }
}

// MARK: - Activity against recovery

/// Each day's activity as a bar and its recovery as a curve over it, on the same 0 to 100 scale. Drag to read a day.
struct BalanceTimeline: View {
    struct Point: Identifiable {
        let date: Date
        let activity: Double?
        let recovery: Double?
        var id: Date { date }
    }

    let points: [Point]
    let today: Date
    @Binding var selection: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown: Double = 0
    @State private var scrub: Date?

    var body: some View {
        let dense = points.count > 10
        // Over a month the curve is a centred five-day mean and each day a dot; over a week the days themselves.
        let calm = dense ? BalanceLog.centered(points.map(\.recovery)) : points.map(\.recovery)
        let curve = zip(points, calm).compactMap { point, value in
            value.map { Point(date: point.date, activity: point.activity, recovery: $0) }
        }
        let days = dense ? points.filter { $0.recovery != nil } : []
        Chart {
            RuleMark(y: .value("Gräns", BalanceZone.threshold))
                .foregroundStyle(GoalStyle.ink.opacity(0.22))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            ForEach(points) { point in
                if let activity = point.activity {
                    BarMark(x: .value("Dag", point.date, unit: .day), y: .value("Aktivitet", activity * grown),
                            width: .ratio(dense ? 0.62 : 0.5))
                        .cornerRadius(dense ? 2 : 4)
                        .foregroundStyle(LinearGradient(colors: [BalancePalette.activity.opacity(0.9),
                                                                 BalancePalette.activity.opacity(0.35)],
                                                        startPoint: .top, endPoint: .bottom))
                        .opacity(selection == nil || selection == point.date ? 1 : 0.35)
                }
            }
            ForEach(curve) { point in
                AreaMark(x: .value("Dag", point.date.addingTimeInterval(43_200)),
                         y: .value("Återhämtning", (point.recovery ?? 0) * grown))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(colors: [BalancePalette.recovery.opacity(0.26),
                                                             BalancePalette.recovery.opacity(0.02)],
                                                    startPoint: .top, endPoint: .bottom))
            }
            ForEach(curve) { point in
                LineMark(x: .value("Dag", point.date.addingTimeInterval(43_200)),
                         y: .value("Återhämtning", (point.recovery ?? 0) * grown))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(BalancePalette.recovery)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(days) { point in
                PointMark(x: .value("Dag", point.date.addingTimeInterval(43_200)),
                          y: .value("Återhämtning", (point.recovery ?? 0) * grown))
                    .symbolSize(14)
                    .foregroundStyle(BalancePalette.recovery.opacity(0.55))
            }
            if let last = points.last(where: { $0.recovery != nil }) {
                PointMark(x: .value("Dag", last.date.addingTimeInterval(43_200)),
                          y: .value("Återhämtning", (last.recovery ?? 0) * grown))
                    .symbolSize(70)
                    .foregroundStyle(BalancePalette.recovery)
            }
            if let selection, let point = points.first(where: { $0.date == selection }), let recovery = point.recovery {
                RuleMark(x: .value("Vald", selection.addingTimeInterval(43_200)))
                    .foregroundStyle(GoalStyle.ink.opacity(0.3))
                PointMark(x: .value("Dag", selection.addingTimeInterval(43_200)), y: .value("Återhämtning", recovery))
                    .symbolSize(90)
                    .foregroundStyle(.white)
                PointMark(x: .value("Dag", selection.addingTimeInterval(43_200)), y: .value("Återhämtning", recovery))
                    .symbolSize(40)
                    .foregroundStyle(BalancePalette.recovery)
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 60, 100]) { value in
                AxisValueLabel()
                    .font(.system(size: 9))
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: dense ? 7 : 1)) { _ in
                AxisValueLabel(format: dense ? .dateTime.day().month(.abbreviated) : .dateTime.weekday(.narrow),
                               centered: !dense)
                    .font(.system(size: 10))
            }
        }
        .chartXSelection(value: $scrub)
        .onChange(of: scrub) { _, value in
            guard let value else { return }
            let day = Calendar.current.startOfDay(for: value)
            if points.contains(where: { $0.date == day }) { selection = day }
        }
        .environment(\.locale, Locale(identifier: "sv_SE"))
        .frame(height: 170)
        .onAppear {
            if reduceMotion { grown = 1 } else { withAnimation(.easeOut(duration: 0.9)) { grown = 1 } }
        }
        .accessibilityLabel("Aktivitet som staplar och återhämtning som kurva, dag för dag")
    }
}

// MARK: - The balance map

/**
 Each whole day as a point by its activity (across) and recovery (up), in four fields split at 60: ready for more,
 in balance, high strain and recharge. The last seven days are joined in order and the newest is marked.
 */
struct BalanceMap: View {
    struct Point: Identifiable {
        let date: Date
        let activity: Double
        let recovery: Double
        var id: Date { date }
    }

    /// Oldest first.
    let points: [Point]
    let newestLabel: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    static func color(_ zone: BalanceZone) -> Color {
        switch zone {
        case .ready: BalancePalette.recovery
        case .balanced: KostPalette.good
        case .strained: BalancePalette.activity
        case .recharge: Color(red: 0.45, green: 0.47, blue: 0.52)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            // 20 to 100 on both axes: lower days sit at the edge, and the four fields are the same size.
            let scale: (Double) -> CGFloat = { CGFloat((min(max($0, 21.5), 98.5) - 20) / 80) }
            let split = CGPoint(x: width * scale(BalanceZone.threshold), y: height * (1 - scale(BalanceZone.threshold)))
            let place: (Point) -> CGPoint = { point in
                CGPoint(x: width * scale(point.activity), y: height * (1 - scale(point.recovery)))
            }
            ZStack(alignment: .topLeading) {
                field(.ready, CGRect(x: 0, y: 0, width: split.x, height: split.y), alignment: .topLeading)
                field(.balanced, CGRect(x: split.x, y: 0, width: width - split.x, height: split.y), alignment: .topTrailing)
                field(.recharge, CGRect(x: 0, y: split.y, width: split.x, height: height - split.y), alignment: .bottomLeading)
                field(.strained, CGRect(x: split.x, y: split.y, width: width - split.x, height: height - split.y),
                      alignment: .bottomTrailing)

                let recent = points.suffix(7).map(place)
                if recent.count > 1 {
                    smooth(recent)
                        .trim(from: 0, to: shown ? 1 : 0)
                        .stroke(GoalStyle.ink.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 3.5]))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 1.2).delay(0.4), value: shown)
                }
                ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                    let age = Double(points.count - 1 - index)
                    let newest = index == points.count - 1
                    let color = Self.color(BalanceZone(activity: point.activity, recovery: point.recovery))
                    Circle()
                        .fill(color.opacity(newest ? 1 : max(0.25, 0.85 - age * 0.04)))
                        .overlay { Circle().strokeBorder(.white, lineWidth: newest ? 2.5 : 1) }
                        .frame(width: newest ? 16 : 9, height: newest ? 16 : 9)
                        .background {
                            if newest {
                                Circle().fill(color.opacity(0.22)).frame(width: 34, height: 34)
                            }
                        }
                        .shadow(color: .black.opacity(newest ? 0.18 : 0), radius: 3, y: 1)
                        .scaleEffect(shown ? 1 : 0.1)
                        .opacity(shown ? 1 : 0)
                        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.7)
                                    .delay(Double(index) * 0.02), value: shown)
                        .position(place(point))
                }
                fieldLabel(.ready, CGRect(x: 0, y: 0, width: split.x, height: split.y), alignment: .topLeading)
                fieldLabel(.balanced, CGRect(x: split.x, y: 0, width: width - split.x, height: split.y),
                           alignment: .topTrailing)
                fieldLabel(.recharge, CGRect(x: 0, y: split.y, width: split.x, height: height - split.y),
                           alignment: .bottomLeading)
                fieldLabel(.strained, CGRect(x: split.x, y: split.y, width: width - split.x, height: height - split.y),
                           alignment: .bottomTrailing)
                if let newest = points.last {
                    let at = place(newest)
                    Text(newestLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(GoalStyle.ink)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.white, in: Capsule())
                        .overlay { Capsule().strokeBorder(GoalStyle.hairline) }
                        .fixedSize()
                        .position(x: min(max(at.x, 24), width - 24), y: at.y > 30 ? at.y - 22 : at.y + 22)
                        .opacity(shown ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut.delay(0.9), value: shown)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .aspectRatio(1.45, contentMode: .fit)
        .onAppear {
            if reduceMotion { shown = true } else { DispatchQueue.main.async { shown = true } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(points.last.map { "Senaste dagen: \(BalanceZone(activity: $0.activity, recovery: $0.recovery).title)" } ?? "Inga dagar ännu")
    }

    private func field(_ zone: BalanceZone, _ rect: CGRect, alignment: Alignment) -> some View {
        Rectangle()
            .fill(Self.color(zone).opacity(zone == .recharge ? 0.06 : 0.09))
            .overlay { Rectangle().strokeBorder(.white, lineWidth: 1) }
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
    }

    /// The field's name in its corner, over the days, so a busy corner never hides it.
    private func fieldLabel(_ zone: BalanceZone, _ rect: CGRect, alignment: Alignment) -> some View {
        Text(zone.title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Self.color(zone))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(.white.opacity(0.8), in: Capsule())
            .padding(5)
            .frame(width: rect.width, height: rect.height, alignment: alignment)
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
    }
}

// MARK: - The body's signals

/// A signal day by day against its usual range, the band of one standard deviation around the mean. Days outside it
/// in the unfavourable direction are marked.
struct SignalChart: View {
    struct Point: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    let points: [Point]
    let usual: ClosedRange<Double>?
    let color: Color
    let higherIsBetter: Bool
    let domain: ClosedRange<Date>
    /// A calmer curve to draw instead of joining the days, over a month.
    var trend: [Point] = []

    var body: some View {
        let values = points.map(\.value) + (usual.map { [$0.lowerBound, $0.upperBound] } ?? [])
        let low = (values.min() ?? 0), high = (values.max() ?? 1)
        let pad = max((high - low) * 0.18, 1)
        Chart {
            if let usual {
                RectangleMark(xStart: .value("Från", domain.lowerBound), xEnd: .value("Till", domain.upperBound),
                              yStart: .value("Lägst", usual.lowerBound), yEnd: .value("Högst", usual.upperBound))
                    .foregroundStyle(color.opacity(0.1))
            }
            ForEach(trend.isEmpty ? points : trend) { point in
                LineMark(x: .value("Dag", point.date), y: .value("Värde", point.value))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            ForEach(points) { point in
                let off = isOff(point.value)
                PointMark(x: .value("Dag", point.date), y: .value("Värde", point.value))
                    .symbolSize(off ? 30 : 12)
                    .foregroundStyle(off ? KostPalette.poor : color.opacity(trend.isEmpty ? 1 : 0.5))
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel().font(.system(size: 9))
            }
        }
        .frame(height: 84)
    }

    private func isOff(_ value: Double) -> Bool {
        guard let usual else { return false }
        return higherIsBetter ? value < usual.lowerBound : value > usual.upperBound
    }
}
