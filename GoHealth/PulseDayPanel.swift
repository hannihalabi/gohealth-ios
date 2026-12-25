import Charts
import SwiftUI

/**
 The pulse through one day, as Garmin draws it: the line from midnight to midnight, blue when calm and red at the top,
 the workouts as bands behind it, the lowest and highest pulse and the day's pulse minutes, the minutes in each zone and
 each workout's own pulse. Arrows step back through the days. The line rises from the day's resting pulse as it opens.
 A tap on a workout, its icon, band or row, widens its band until it fills the chart: the whole panel is then that
 workout, with every reading, until "Hela dagen".
 */
struct PulseDayPanel: View {
    @ObservedObject var health: HealthStore
    let zones: PulseZones

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Days before today.
    @State private var back = 0
    @State private var shown: CGFloat = 0
    /// The workout on show, kept until its band has closed again.
    @State private var lens: Lens?
    /// 0 for the day, 1 for the workout; runs between them as the band widens.
    @State private var zoom: CGFloat = 0
    @State private var kilometerPulse: [KilometerPulse] = []
    @State private var kilometerLoading = false
    @State private var kilometerError = false

    private struct KilometerRequest: Equatable {
        let start: Date
        let end: Date
        let pulseRevision: Int
        let newestPulse: Date?
        let distanceToday: Double?
    }

    /// A workout and where its band lies across the chart.
    private struct Lens {
        let workout: WorkoutReading
        let begin: Date
        let finish: Date
        /// The band's width, as a share of the chart's.
        let width: CGFloat
        /// The point that stays put while the band grows to the full width.
        let anchor: UnitPoint
    }

    private let calendar = Calendar.current
    /// How far back the arrows go.
    private static let days = 30

    var body: some View {
        let start = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: .now)) ?? .now
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let samples = health.pulse(from: start, to: end.addingTimeInterval(PulseZones.reach))
        let day = PulseMinutesLog.day(start, samples, zones: zones, calendar: calendar)
        // The night that ended this morning, and the day's calmest half hour.
        let resting = health.restingPulse()
        let nightPulse = resting.night[start], dayPulse = resting.day[start]
        let workouts = health.workouts.filter { workout in
            workout.start.map { calendar.isDate($0, inSameDayAs: start) } ?? false
        }
        let oldest = health.heartRateHistory.last?.date

        let open = zoom > 0 ? lens : nil
        let session = lens.map { session($0) }
        let request = KilometerRequest(start: open?.begin ?? start, end: open?.finish ?? end,
                                       pulseRevision: health.heartRateHistory.count,
                                       newestPulse: health.heartRateHistory.first?.date,
                                       distanceToday: health.metricHistory["distance"]?.first { calendar.isDate($0.date, inSameDayAs: start) }?.numericValue)

        VStack(alignment: .leading, spacing: 16) {
            PanelLabel(open == nil ? "Pulsen under dagen" : "Pulsen under passet")
            if let open {
                sessionHeader(open)
            } else {
                dayPicker(start, canGoBack: back < Self.days && (oldest.map { $0 < start } ?? false))
            }

            if day.samples.isEmpty {
                Text("Ingen puls från klockan den här dagen.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ZStack {
                    chart(day, from: start, to: end, base: [nightPulse, dayPulse, day.lowest].compactMap { $0 }.min() ?? 60, workouts: workouts)
                        .scaleEffect(x: lens.map { 1 + (1 / $0.width - 1) * zoom } ?? 1, anchor: lens?.anchor ?? .center)
                        .animation(.easeOut(duration: zoom > 0 ? 0.28 : 0.4)) { $0.opacity(zoom > 0 ? 0 : 1) }
                        .allowsHitTesting(zoom == 0)
                        .accessibilityHidden(zoom > 0)
                    if let lens {
                        PulseSessionChart(begin: lens.begin, finish: lens.finish, samples: around(lens), zones: zones)
                            .scaleEffect(x: lens.width + (1 - lens.width) * zoom, anchor: lens.anchor)
                            .opacity(zoom)
                    }
                }
                .frame(height: 236 + 54 * zoom)
                .clipped()

                let detail = open == nil ? day : session ?? day
                HStack(spacing: 8) {
                    if open == nil {
                        stat(nightPulse.map { "\(Int($0.rounded()))" } ?? "–", "", RestingPulse.night.title,
                             color: BalancePalette.pulse(.night), spoken: RestingPulse.night.spoken)
                        stat(dayPulse.map { "\(Int($0.rounded()))" } ?? "–", "", RestingPulse.day.title,
                             color: BalancePalette.pulse(.day), spoken: RestingPulse.day.spoken)
                        stat(detail.peak.map { "\(Int($0.rounded()))" } ?? "–", "", "Hög", spoken: "Högsta puls")
                    } else {
                        stat(detail.mean.map { "\(Int($0.rounded()))" } ?? "–", "slag/min", "Snitt")
                        stat(detail.peak.map { "\(Int($0.rounded()))" } ?? "–", "slag/min", "Hög")
                    }
                    stat("\(Int(detail.pulseMinutes.rounded()))", "min", "HPₘ", color: DailyGoalPage.pulse.main)
                }
                // Move as one while the chart grows, their numbers rolling in place.
                .contentTransition(.numericText())
                .geometryGroup()
                kilometerPanel
                zonesView(detail)
                    .contentTransition(.numericText())
                    .geometryGroup()
                if open == nil, !workouts.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(workouts) { workout in
                            if let lens = makeLens(workout, from: start, to: end) { workoutRow(lens) }
                        }
                    }
                }
            }
        }
        .goalPanel()
        .modifier(Reveal(shown: $shown, duration: 1.2))
        .task(id: request) {
            kilometerPulse = []
            kilometerLoading = true
            kilometerError = false
            do {
                let intervals = try await health.pulseDistanceIntervals(from: request.start, to: request.end)
                try Task.checkCancellation()
                let pulse = health.pulse(from: request.start.addingTimeInterval(-PulseZones.reach),
                                         to: request.end.addingTimeInterval(PulseZones.reach))
                kilometerPulse = PulseDistanceLog.kilometers(intervals, pulse: pulse)
                kilometerLoading = false
            } catch is CancellationError {
                // A new day or workout started its own request.
            } catch {
                guard !Task.isCancelled else { return }
                kilometerError = true
                kilometerLoading = false
            }
        }
    }

    @ViewBuilder
    private var kilometerPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Puls/km")
                Spacer()
                Text(PulseDistanceLog.average(kilometerPulse).map { "\(Int($0.rounded())) slag/min" } ?? "—")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            if kilometerLoading {
                ProgressView().controlSize(.small)
            } else if kilometerError {
                Text("Distansen kunde inte hämtas.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if kilometerPulse.isEmpty {
                Text("Ingen hel kilometer gång eller löpning finns för perioden.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                DisclosureGroup("\(kilometerPulse.count) hela km · puls per kilometer") {
                    ForEach(kilometerPulse) { split in
                        HStack {
                            Text("Km \(split.id)")
                            Spacer()
                            Text(split.mean.map { "\(Int($0.rounded())) slag/min" } ?? "—")
                                .monospacedDigit()
                            if split.coverage < 0.995 {
                                Text("\(Int((split.coverage * 100).rounded())) % data")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                    }
                }
                .font(.footnote)
            }
            Text("Uppskattad medelpuls under hela kilometrar gång/löpning, från tidsmatchad puls och distans. Påverkar inte HPₘ-målet.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: A workout up close

    private func makeLens(_ workout: WorkoutReading, from start: Date, to end: Date) -> Lens? {
        guard let begin = workout.start, let minutes = workout.minutes, minutes > 0 else { return nil }
        let finish = begin.addingTimeInterval(minutes * 60)
        // The plot starts after the numbers on its left, about a tenth of the way in.
        let lead = 0.1, length = end.timeIntervalSince(start)
        func across(_ date: Date) -> Double { lead + (1 - lead) * min(max(date.timeIntervalSince(start) / length, 0), 1) }
        let width = max(across(finish) - across(begin), 0.04)
        let left = min(max((across(begin) + across(finish) - width) / 2, 0), 1 - width)
        return Lens(workout: workout, begin: begin, finish: finish, width: width,
                    anchor: UnitPoint(x: left / (1 - width), y: 0.5))
    }

    /// The workout's own readings, from the whole history so one past midnight is whole.
    private func session(_ lens: Lens) -> PulseDay {
        PulseMinutesLog.session(from: lens.begin, to: lens.finish, readings(from: lens.begin, to: lens.finish), zones: zones)
    }

    private func around(_ lens: Lens) -> [PulseSample] {
        let margin = PulseSessionChart.margin(lens.finish.timeIntervalSince(lens.begin))
        return readings(from: lens.begin.addingTimeInterval(-margin), to: lens.finish.addingTimeInterval(margin))
            .sorted { $0.date < $1.date }
    }

    private func readings(from: Date, to: Date) -> [PulseSample] {
        health.pulse(from: from, to: to)
    }

    private func expand(_ lens: Lens) {
        self.lens = lens
        guard !reduceMotion else { zoom = 1; return }
        // Once the workout's chart is in place over its band, let it grow.
        DispatchQueue.main.async { withAnimation(.smooth(duration: 0.55)) { zoom = 1 } }
    }

    private func collapse() {
        guard !reduceMotion else { zoom = 0; lens = nil; return }
        withAnimation(.smooth(duration: 0.45)) { zoom = 0 } completion: { if zoom == 0 { lens = nil } }
    }

    private func sessionHeader(_ lens: Lens) -> some View {
        HStack(spacing: 12) {
            workoutTitle(lens)
            Spacer(minLength: 8)
            Button(action: collapse) {
                Label("Hela dagen", systemImage: "arrow.down.right.and.arrow.up.left")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(GoalStyle.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(GoalStyle.page, in: Capsule())
            }
            .buttonStyle(.plain)
        }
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
        let parts = PulseMinutesLog.parts(points)
        let low = 40.0
        let high = max(200, (day.peak ?? 0) + 10)
        let gradients = PulsePalette.gradients(points, parts: parts, zones: zones)
        let lenses = workouts.compactMap { makeLens($0, from: start, to: end) }

        return Chart {
            ForEach(lenses, id: \.workout.id) { lens in
                RectangleMark(xStart: .value("Start", lens.begin), xEnd: .value("Slut", min(lens.finish, end)),
                              yStart: .value("Puls", low), yEnd: .value("Puls", high))
                    .foregroundStyle(PulsePalette.workout.opacity(0.10))
            }
            // Over this line the minutes count.
            RuleMark(y: .value("Gräns", PulseZones.threshold))
                .foregroundStyle(GoalStyle.ink.opacity(0.35))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .top, alignment: .leading, spacing: 1) {
                    Text("\(Int(PulseZones.threshold))")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                LineMark(x: .value("Tid", point.date), y: .value("Puls", base + (point.bpm - base) * Double(shown)),
                         series: .value("Del", parts[index]))
                    .interpolationMethod(.linear)
                    .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(gradients[parts[index]] ?? PulsePalette.plain(1))
            }
        }
        .chartXScale(domain: start...end)
        // Room over the plot for the workouts' icons.
        .chartYScale(domain: low...high, range: .plotDimension(startPadding: 0, endPadding: 28))
        .chartXAxis {
            AxisMarks(values: stride(from: 0, to: 24, by: 4).compactMap { calendar.date(byAdding: .hour, value: $0, to: start) }) { value in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                pulseTimeLabel(value, .dateTime.hour(.twoDigits(amPM: .omitted)))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .stride(by: 40)) { _ in
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
                AxisValueLabel()
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame {
                    ForEach(lenses, id: \.workout.id) { lens in
                        if let left = proxy.position(forX: lens.begin), let right = proxy.position(forX: min(lens.finish, end)) {
                            workoutButton(lens, width: max(right - left, 44), height: geometry[plot].height,
                                          readable: day.samples.contains { $0.date >= lens.begin && $0.date < lens.finish })
                                .position(x: geometry[plot].minX + (left + right) / 2, y: geometry[plot].midY)
                                // Before the band grows, so the icon is not drawn out wide.
                                .animation(.easeOut(duration: 0.12)) { $0.opacity(self.lens == nil ? 1 : 0) }
                        }
                    }
                }
            }
        }
        .environment(\.locale, Locale(identifier: "sv_SE"))
        .accessibilityLabel("Pulsen under dagen, från \(Int((day.lowest ?? 0).rounded())) till \(Int((day.peak ?? 0).rounded())) slag per minut")
    }

    /// A workout's icon over its band; both open the workout, where the watch read the pulse.
    private func workoutButton(_ lens: Lens, width: CGFloat, height: CGFloat, readable: Bool) -> some View {
        Button { expand(lens) } label: {
            Image(systemName: lens.workout.symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(PulsePalette.workout, in: Circle())
                .shadow(color: PulsePalette.workout.opacity(0.35), radius: 3, y: 1)
                .frame(width: width, height: height, alignment: .top)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!readable)
        .accessibilityLabel("\(lens.workout.title), visa pulsen under passet")
    }

    private func stat(_ value: String, _ unit: String, _ title: String, color: Color = GoalStyle.ink,
                      spoken: String? = nil) -> some View {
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(spoken ?? title), \(value) \(unit.isEmpty ? "slag per minut" : unit)")
    }

    // MARK: Zones

    /// Minutes in each zone, the highest first.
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

    /// A workout with its own pulse: the mean and the highest while it lasted, and the pulse minutes it gave. A tap opens
    /// it in the chart.
    private func workoutRow(_ lens: Lens) -> some View {
        let session = session(lens)
        return Button { expand(lens) } label: {
            HStack(spacing: 12) {
                workoutTitle(lens)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    if let mean = session.mean, let peak = session.peak {
                        Text("Snitt \(Int(mean.rounded())) · max \(Int(peak.rounded()))")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                    }
                    Text("+\(Int(session.pulseMinutes.rounded())) HPₘ")
                        .accessibilityLabel("\(Int(session.pulseMinutes.rounded())) minuter med hög puls")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DailyGoalPage.pulse.main)
                }
                if !session.samples.isEmpty {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(session.samples.isEmpty)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Visar pulsen under passet")
    }

    private func workoutTitle(_ lens: Lens) -> some View {
        let time = Date.FormatStyle.dateTime.hour().minute().locale(Locale(identifier: "sv_SE"))
        return HStack(spacing: 12) {
            Image(systemName: lens.workout.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(PulsePalette.workout, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(lens.workout.title)
                    .font(.subheadline.weight(.semibold))
                Text("\(lens.begin.formatted(time))–\(lens.finish.formatted(time)) · \(TrainingLog.duration(lens.workout.minutes ?? 0))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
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

    static func plain(_ zone: Int) -> LinearGradient {
        LinearGradient(colors: [self.zone(zone)], startPoint: .bottom, endPoint: .top)
    }

    /// A line's colours by zone, for each unbroken part of it. A line's gradient spans the line itself, from its lowest
    /// point to its highest, so each part gets stops placed by its own range: blue at rest, red only where the pulse
    /// really reaches zone 5.
    static func gradients(_ points: [PulseSample], parts: [Int], zones: PulseZones) -> [Int: LinearGradient] {
        Dictionary(grouping: points.indices, by: { parts[$0] }).mapValues { indices in
            let values = indices.map { points[$0].bpm }
            guard let bottom = values.min(), let top = values.max(), top > bottom else { return plain(zones.zone(values.first ?? 0)) }
            // Only the zones the line reaches: a colour above its highest point would tint the top.
            let stops = (0...zones.zone(top)).map { zone -> Gradient.Stop in
                let location = zone == 0 ? 0 : (zones.floor(of: zone) - bottom) / (top - bottom)
                return .init(color: self.zone(zone), location: min(max(location, 0), 1))
            }
            return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
        }
    }
}
