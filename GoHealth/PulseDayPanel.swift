import Charts
import SwiftUI

/**
 The pulse through one day, as Garmin draws it: the line from midnight to midnight, blue when calm and red at the top,
 the workouts as bands behind it, the lowest and highest pulse and the day's pulse minutes, the minutes in each zone and
 each workout's own pulse. Arrows step back through the days. The line rises from the day's resting pulse as it opens.
 */
struct PulseDayPanel: View {
    @ObservedObject var health: HealthStore
    let zones: PulseZones

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Days before today.
    @State private var back = 0
    @State private var shown: CGFloat = 0

    private let calendar = Calendar.current
    /// How far back the arrows go.
    private static let days = 30

    var body: some View {
        let start = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: .now)) ?? .now
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let samples = health.heartRateHistory
            .filter { $0.date >= start && $0.date < end.addingTimeInterval(PulseZones.reach) }
            .map { PulseSample(date: $0.date, bpm: $0.beatsPerMinute) }
        let day = PulseMinutesLog.day(start, samples, zones: zones, calendar: calendar)
        // The day's resting pulse from Apple Hälsa, never above the lowest reading the day has so far.
        let resting = [health.restingHeartRateHistory.first { calendar.isDate($0.date, inSameDayAs: start) }?.beatsPerMinute,
                       day.lowest].compactMap { $0 }.min()
        let workouts = health.workouts.filter { workout in
            workout.start.map { calendar.isDate($0, inSameDayAs: start) } ?? false
        }
        let oldest = health.heartRateHistory.map(\.date).min()

        VStack(alignment: .leading, spacing: 16) {
            PanelLabel("Pulsen under dagen")
            dayPicker(start, canGoBack: back < Self.days && (oldest.map { $0 < start } ?? false))

            if day.samples.isEmpty {
                Text("Ingen puls från klockan den här dagen.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                chart(day, from: start, to: end, base: resting ?? 60, workouts: workouts)
                HStack(spacing: 8) {
                    stat(resting.map { "\(Int($0.rounded()))" } ?? "–", "slag/min", "Vilo")
                    stat(day.peak.map { "\(Int($0.rounded()))" } ?? "–", "slag/min", "Hög")
                    stat("\(Int(day.pulseMinutes.rounded()))", "min", "Pulsminuter", color: DailyGoalPage.pulse.main)
                }
                zonesView(day)
                if !workouts.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(workouts) { workout in
                            workoutRow(workout, day: day)
                        }
                    }
                }
            }
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.2))
    }

    // MARK: Day

    private func dayPicker(_ start: Date, canGoBack: Bool) -> some View {
        HStack {
            arrow("chevron.left", label: "Dagen före", enabled: canGoBack) { back += 1 }
            Spacer()
            Text(name(start))
                .font(.headline)
                .contentTransition(.opacity)
            Spacer()
            arrow("chevron.right", label: "Dagen efter", enabled: back > 0) { back -= 1 }
        }
    }

    private func arrow(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            shown = 0
            action()
            if reduceMotion { shown = 1 } else {
                DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.9)) { shown = 1 } }
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(enabled ? GoalStyle.ink : Color.secondary.opacity(0.4))
                .frame(width: 34, height: 34)
                .background(GoalStyle.page, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func name(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "Idag" }
        if calendar.isDateInYesterday(date) { return "Igår" }
        let text = date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "sv_SE")))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: Chart

    private func chart(_ day: PulseDay, from start: Date, to end: Date, base: Double,
                       workouts: [WorkoutReading]) -> some View {
        let points = PulseMinutesLog.thinned(day.samples, to: 360)
        // A new line where the watch was off for longer than a reading holds.
        var part = 0
        let parts: [Int] = points.indices.map { index in
            if index > 0, points[index].date.timeIntervalSince(points[index - 1].date) > PulseZones.reach { part += 1 }
            return part
        }
        let low = 40.0
        let high = max(200, (day.peak ?? 0) + 10)
        // A line's gradient spans the line itself, from its lowest point to its highest, so each part gets stops
        // placed by its own range: blue at rest, red only where the pulse really reaches zone 5.
        let gradients: [Int: LinearGradient] = Dictionary(grouping: points.indices, by: { parts[$0] }).mapValues { indices in
            let values = indices.map { points[$0].bpm }
            let bottom = values.min() ?? low, top = values.max() ?? high
            func at(_ bpm: Double) -> Double { top > bottom ? min(max((bpm - bottom) / (top - bottom), 0), 1) : 0 }
            let stops = (0...5).map { zone -> Gradient.Stop in
                .init(color: PulsePalette.zone(zone), location: zone == 0 ? 0 : at(zones.floor(of: zone)))
            }
            // A part that stays within one zone is that zone's colour.
            return top > bottom ? LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
                : LinearGradient(colors: [PulsePalette.zone(zones.zone(top))], startPoint: .bottom, endPoint: .top)
        }

        return Chart {
            ForEach(workouts) { workout in
                if let begin = workout.start, let minutes = workout.minutes {
                    RectangleMark(xStart: .value("Start", begin), xEnd: .value("Slut", begin.addingTimeInterval(minutes * 60)),
                                  yStart: .value("Puls", low), yEnd: .value("Puls", high))
                        .foregroundStyle(PulsePalette.workout.opacity(0.10))
                        .annotation(position: .top, alignment: .center, spacing: 2) {
                            Image(systemName: workout.symbol)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 18, height: 18)
                                .background(PulsePalette.workout, in: Circle())
                        }
                }
            }
            ForEach([2, 4], id: \.self) { zone in
                RuleMark(y: .value("Zon", zones.floor(of: zone)))
                    .foregroundStyle(GoalStyle.ink.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .trailing, spacing: 1) {
                        Text(zone == 2 ? "60 %" : "80 %")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
            }
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                LineMark(x: .value("Tid", point.date), y: .value("Puls", base + (point.bpm - base) * Double(shown)),
                         series: .value("Del", parts[index]))
                    .interpolationMethod(.linear)
                    .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(gradients[parts[index]] ?? LinearGradient(colors: [PulsePalette.zone(1)],
                                                                                  startPoint: .bottom, endPoint: .top))
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: low...high)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 4)) { _ in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .omitted)))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .stride(by: 40)) { _ in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel()
            }
        }
        .environment(\.locale, Locale(identifier: "sv_SE"))
        .frame(height: 210)
        .accessibilityLabel("Pulsen under dagen, från \(Int((day.lowest ?? 0).rounded())) till \(Int((day.peak ?? 0).rounded())) slag per minut")
    }

    private func stat(_ value: String, _ unit: String, _ title: String, color: Color = GoalStyle.ink) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            (Text(value).font(.title3.weight(.bold)).foregroundColor(color)
                + Text(" \(unit)").font(.caption2.weight(.semibold)).foregroundColor(.secondary))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Zones

    /// Minutes in each zone, the highest first, with what a minute is worth in pulse minutes.
    private func zonesView(_ day: PulseDay) -> some View {
        let longest = max(day.zoneMinutes.values.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Tid i pulszoner")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach((1...5).reversed(), id: \.self) { zone in
                let minutes = day.zoneMinutes[zone] ?? 0
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Zon \(zone)")
                            .font(.caption.weight(.semibold))
                        Text(range(zone))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .frame(width: 58, alignment: .leading)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.black.opacity(0.04))
                            Capsule()
                                .fill(PulsePalette.zone(zone))
                                .frame(width: max(minutes > 0 ? 6 : 0, geometry.size.width * minutes / longest * shown))
                        }
                    }
                    .frame(height: 10)
                    Text(TrainingLog.duration(minutes))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .frame(width: 64, alignment: .trailing)
                    Text(zone >= 4 ? "×2" : zone >= 2 ? "×1" : "")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(zone >= 4 ? DailyGoalPage.pulse.main : .secondary)
                        .frame(width: 20, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func range(_ zone: Int) -> String {
        let from = Int(zones.floor(of: zone).rounded())
        return zone == 5 ? "\(from)+" : "\(from)–\(Int(zones.floor(of: zone + 1).rounded()) - 1)"
    }

    // MARK: Workouts

    /// A workout with its own pulse: the mean and the highest while it lasted, and the pulse minutes it gave.
    private func workoutRow(_ workout: WorkoutReading, day: PulseDay) -> some View {
        let begin = workout.start ?? .now
        let finish = begin.addingTimeInterval((workout.minutes ?? 0) * 60)
        let slice = day.slice(from: begin, to: finish, zones: zones)
        let mean = slice.samples.isEmpty ? nil : slice.samples.reduce(0) { $0 + $1.bpm } / Double(slice.samples.count)
        let peak = slice.samples.map(\.bpm).max()
        let time = Date.FormatStyle.dateTime.hour().minute().locale(Locale(identifier: "sv_SE"))
        return HStack(spacing: 12) {
            Image(systemName: workout.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(PulsePalette.workout, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.title)
                    .font(.subheadline.weight(.semibold))
                Text("\(begin.formatted(time))–\(finish.formatted(time)) · \(TrainingLog.duration(workout.minutes ?? 0))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let mean, let peak {
                    Text("Snitt \(Int(mean.rounded())) · max \(Int(peak.rounded()))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
                Text("+\(Int(slice.pulseMinutes.rounded())) pulsminuter")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(DailyGoalPage.pulse.main)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

enum PulsePalette {
    /// The workouts' bands and badges, as Garmin marks them.
    static let workout = Color(red: 0.24, green: 0.70, blue: 0.40)

    /// Calm blue under zone 1, then teal, green, orange and red up through the zones.
    static func zone(_ zone: Int) -> Color {
        switch zone {
        case 5: Color(red: 0.90, green: 0.24, blue: 0.28)
        case 4: Color(red: 0.97, green: 0.58, blue: 0.18)
        case 3: Color(red: 0.45, green: 0.76, blue: 0.30)
        case 2: Color(red: 0.16, green: 0.70, blue: 0.64)
        case 1: Color(red: 0.25, green: 0.56, blue: 0.95)
        default: Color(red: 0.42, green: 0.58, blue: 0.86)
        }
    }
}
