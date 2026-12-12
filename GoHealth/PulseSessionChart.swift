import Charts
import SwiftUI

/**
 One workout's pulse up close: every reading from a little before it to a little after, over the zones as coloured
 fields, with the highest marked. What lies outside the workout is paler. A drag reads the pulse at a time.
 */
struct PulseSessionChart: View {
    let begin: Date
    let finish: Date
    /// The readings from `margin` before the workout to `margin` after it, oldest first.
    let samples: [PulseSample]
    let zones: PulseZones

    @State private var selection: Date?

    /// How much to show on either side: five minutes, or more for a long workout.
    static func margin(_ length: TimeInterval) -> TimeInterval { max(5 * 60, length * 0.06) }

    private static let swedish = Locale(identifier: "sv_SE")

    var body: some View {
        let points = PulseMinutesLog.thinned(samples, to: 700)
        let parts = PulseMinutesLog.parts(points)
        let gradients = PulsePalette.gradients(points, parts: parts, zones: zones)
        let margin = Self.margin(finish.timeIntervalSince(begin))
        let from = begin.addingTimeInterval(-margin), to = finish.addingTimeInterval(margin)
        let low = (((points.map(\.bpm).min() ?? 60) - 6) / 10).rounded(.down) * 10
        let high = (((points.map(\.bpm).max() ?? 160) + 8) / 10).rounded(.up) * 10
        let fields = (0...5).compactMap { zone -> Field? in
            let bottom = max(zone == 0 ? low : zones.floor(of: zone), low)
            let top = min(zone == 5 ? high : zones.floor(of: zone + 1), high)
            return top > bottom ? Field(zone: zone, bottom: bottom, top: top) : nil
        }
        let peak = points.filter { $0.date >= begin && $0.date < finish }.max { $0.bpm < $1.bpm }
        let selected = selection.flatMap { date in
            points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }

        Chart {
            ForEach(fields) { field in
                RectangleMark(xStart: .value("Start", from), xEnd: .value("Slut", to),
                              yStart: .value("Puls", field.bottom), yEnd: .value("Puls", field.top))
                    .foregroundStyle(PulsePalette.zone(field.zone).opacity(field.zone == 0 ? 0.05 : 0.11))
            }
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                LineMark(x: .value("Tid", point.date), y: .value("Puls", point.bpm), series: .value("Del", parts[index]))
                    .interpolationMethod(.linear)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(gradients[parts[index]] ?? PulsePalette.plain(1))
            }
            // Few readings: show where they are, so the line between them is not taken for more than it is.
            if points.count <= 60 {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    PointMark(x: .value("Tid", point.date), y: .value("Puls", point.bpm))
                        .symbolSize(14)
                        .foregroundStyle(PulsePalette.zone(zones.zone(point.bpm)))
                }
            }
            ForEach([(from, begin), (finish, to)], id: \.0) { side in
                RectangleMark(xStart: .value("Start", side.0), xEnd: .value("Slut", side.1),
                              yStart: .value("Puls", low), yEnd: .value("Puls", high))
                    .foregroundStyle(.white.opacity(0.6))
            }
            ForEach([begin, finish], id: \.self) { edge in
                RuleMark(x: .value("Tid", edge), yStart: .value("Puls", low), yEnd: .value("Puls", high))
                    .foregroundStyle(PulsePalette.workout)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            if let peak, selected == nil {
                PointMark(x: .value("Tid", peak.date), y: .value("Puls", peak.bpm))
                    .symbolSize(46)
                    .foregroundStyle(PulsePalette.zone(zones.zone(peak.bpm)))
                    .annotation(position: .top, spacing: 3, overflowResolution: .init(x: .fit(to: .plot), y: .disabled)) {
                        Text("\(Int(peak.bpm.rounded()))")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(PulsePalette.zone(zones.zone(peak.bpm)))
                    }
            }
            if let selected {
                RuleMark(x: .value("Tid", selected.date), yStart: .value("Puls", low), yEnd: .value("Puls", high))
                    .foregroundStyle(GoalStyle.ink.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        callout(selected)
                    }
                PointMark(x: .value("Tid", selected.date), y: .value("Puls", selected.bpm))
                    .symbolSize(60)
                    .foregroundStyle(PulsePalette.zone(zones.zone(selected.bpm)))
            }
        }
        .chartXScale(domain: from...to)
        // Room over the plot for the reading under the finger.
        .chartYScale(domain: low...high, range: .plotDimension(startPadding: 0, endPadding: 36))
        .chartXSelection(value: $selection)
        .chartXAxis {
            AxisMarks(values: marks(from: from, to: to)) { value in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                pulseTimeLabel(value, .dateTime.hour().minute())
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: Array(stride(from: low, through: high, by: high - low > 60 ? 20 : 10))) { _ in
                AxisValueLabel()
            }
            AxisMarks(position: .trailing, values: fields.filter { $0.zone > 0 && $0.top - $0.bottom >= 8 }.map(\.middle)) { value in
                if let middle = value.as(Double.self) {
                    AxisValueLabel {
                        Text("Zon \(zones.zone(middle))")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(PulsePalette.zone(zones.zone(middle)))
                    }
                }
            }
        }
        .environment(\.locale, Self.swedish)
        .accessibilityLabel(peak.map { "Pulsen under passet, högst \(Int($0.bpm.rounded())) slag per minut klockan "
            + $0.date.formatted(.dateTime.hour().minute().locale(Self.swedish)) } ?? "Pulsen under passet")
    }

    /// A zone's part of the plot.
    private struct Field: Identifiable {
        let zone: Int
        let bottom: Double
        let top: Double
        var id: Int { zone }
        var middle: Double { (bottom + top) / 2 }
    }

    private func callout(_ sample: PulseSample) -> some View {
        HStack(spacing: 6) {
            Text("\(Int(sample.bpm.rounded())) slag/min")
                .font(.caption.weight(.bold))
                .foregroundStyle(PulsePalette.zone(zones.zone(sample.bpm)))
            Text(sample.date.formatted(.dateTime.hour().minute().locale(Self.swedish)))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.white, in: Capsule())
        .shadow(color: .black.opacity(0.14), radius: 4, y: 1)
    }

    /// Marks on whole clock times: 20:20, 20:40, not twenty minutes from wherever the workout began.
    private func marks(from: Date, to: Date) -> [Date] {
        let step = Double(PulseMinutesLog.tickMinutes(to.timeIntervalSince(from)) * 60)
        let midnight = Calendar.current.startOfDay(for: from)
        let first = (from.timeIntervalSince(midnight) / step).rounded(.up) * step
        return stride(from: first, through: to.timeIntervalSince(midnight), by: step).map { midnight.addingTimeInterval($0) }
    }
}

/// A time centred under its mark. Charts would start it at the mark; a label one point wide hangs evenly over both sides.
func pulseTimeLabel(_ value: AxisValue, _ format: Date.FormatStyle) -> some AxisMark {
    AxisValueLabel(horizontalSpacing: 0) {
        if let date = value.as(Date.self) {
            Text(date, format: format.locale(Locale(identifier: "sv_SE")))
                .fixedSize()
                .frame(width: 1)
        }
    }
}
