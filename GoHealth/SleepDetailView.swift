import Charts
import SwiftUI

/**
 Sömn: a night as a timeline of its stages, time in each stage, GoHealth's own sleep score with what made it, and the
 body during the night; or 7 nights, 4 weeks or a year as stacked bars. Everything comes from Apple Health on this
 iPhone; Garmin's own score, stress and Body Battery are not shared there.
 */
struct SleepDetailView: View {
    @ObservedObject var health: HealthStore
    var isBeta = false

    private enum Span: String, CaseIterable, Identifiable {
        case night, week, month, year
        var id: Self { self }
        var title: String {
            switch self {
            case .night: "Natt"
            case .week: "7 nätter"
            case .month: "4 veckor"
            case .year: "1 år"
            }
        }
        var nights: Int {
            switch self {
            case .night: 1
            case .week: 7
            case .month: 28
            case .year: 365
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var span = Span.night
    /// The wake day of the night shown; the newest when nil.
    @State private var shownNight: Date?
    private let calendar = Calendar.current

    private var nights: [SleepNight] { health.sleepNights }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                picker
                if nights.isEmpty {
                    ContentUnavailableView("Ingen sömn registrerad", systemImage: "moon",
                                           description: Text("Sömn från Garmin visas här när den har synkats till Apple Hälsa."))
                        .padding(.top, 40)
                } else if span == .night {
                    nightPages
                } else {
                    spanPage
                }
                if isBeta {
                    Text("Testdata")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(SleepStyle.page.ignoresSafeArea())
        .navigationTitle("Sömn")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Picker

    private var picker: some View {
        HStack(spacing: 0) {
            ForEach(Span.allCases) { option in
                let selected = option == span
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { span = option }
                } label: {
                    Text(option.title)
                        .font(.footnote.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? SleepStyle.ink : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(.white)
                                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(SleepStyle.hairline) }
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    // MARK: One night

    @ViewBuilder
    private var nightPages: some View {
        let index = shownNight.flatMap { day in nights.firstIndex { $0.wakeDay == day } } ?? 0
        let night = nights[index]
        let score = SleepScore.make(night)

        navigator(night, index: index)
        if let score { scorePanel(score, night: night) }
        else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Sömntid: \(SleepNights.duration(night.asleep))").font(.headline)
                Text("Sömnbetyget kräver registrerade sömnstadier för att bedöma REM.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .sleepPanel()
        }
        let weekStart = calendar.date(byAdding: .day, value: -6, to: night.wakeDay) ?? night.wakeDay
        remAveragePanel(nights.filter { $0.wakeDay >= weekStart && $0.wakeDay <= night.wakeDay }, period: "7 nätter fram till vald natt")
        timelinePanel(night)
        if night.hasStages { stagesPanel(night) }
        if let score { factorsPanel(score) }
        bodyPanel(night)
    }

    /// Older to the left, newer to the right, as on a timeline.
    private func navigator(_ night: SleepNight, index: Int) -> some View {
        HStack {
            stepButton("chevron.left", label: "Föregående natt", enabled: index + 1 < nights.count) {
                shownNight = nights[index + 1].wakeDay
            }
            Spacer()
            VStack(spacing: 2) {
                Text(SleepNights.name(wakeDay: night.wakeDay, calendar: calendar).capitalizedFirst)
                    .font(.headline)
                Text("\(clock(night.start))–\(clock(night.end))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(SleepNights.spokenName(wakeDay: night.wakeDay, calendar: calendar))
            Spacer()
            stepButton("chevron.right", label: "Nästa natt", enabled: index > 0) {
                shownNight = nights[index - 1].wakeDay
            }
        }
        .padding(.vertical, 4)
    }

    private func stepButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(SleepStyle.hairline) }
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? SleepStyle.ink : Color.secondary.opacity(0.4))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func scorePanel(_ score: SleepScore, night: SleepNight) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .lastTextBaseline) {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text("\(score.total)")
                        .font(.system(size: 46, weight: .semibold))
                        .monospacedDigit()
                    Text("/ 100")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(score.rating)
                        .font(.title3.weight(.semibold))
                    Text(SleepNights.duration(night.asleep))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            // Each factor's part of the score: its width is its weight, its fill what the night earned.
            GeometryReader { proxy in
                let weights = score.factors.reduce(0) { $0 + $1.weight }
                HStack(spacing: 3) {
                    ForEach(score.factors) { factor in
                        let width = (proxy.size.width - 3 * CGFloat(score.factors.count - 1)) * factor.weight / weights
                        ZStack(alignment: .leading) {
                            Rectangle().fill(SleepStyle.ink.opacity(0.08))
                            Rectangle().fill(SleepStyle.scoreColor(factor.share)).frame(width: width * factor.share)
                        }
                        .frame(width: width)
                    }
                }
            }
            .frame(height: 6)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            Text("GoHealth-sömnpoäng · egen beräkning")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .sleepPanel()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sömnpoäng \(score.total) av 100, \(score.rating), sömntid \(SleepNights.duration(night.asleep))")
    }

    private func timelinePanel(_ night: SleepNight) -> some View {
        let lanes: [SleepStage] = night.hasStages ? [.awake, .rem, .light, .deep] : [.awake, .unspecified]
        let timeline = night.timeline
        return VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Tidslinje")
            Chart {
                ForEach(Array(timeline.enumerated()), id: \.offset) { _, segment in
                    RectangleMark(xStart: .value("Start", segment.start), xEnd: .value("Slut", segment.end),
                                  y: .value("Stadium", lane(segment.stage, hasStages: night.hasStages).title),
                                  height: .ratio(segment.stage == .awake ? 0.5 : 0.82))
                        .foregroundStyle(SleepStyle.color(lane(segment.stage, hasStages: night.hasStages)))
                }
            }
            .chartYScale(domain: lanes.map(\.title))
            .chartXScale(domain: night.start...night.end)
            // Falling asleep under the left edge, waking under the right, both inside the panel.
            .chartXAxis {
                AxisMarks(values: [night.start]) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute(), anchor: .topLeading)
                }
                AxisMarks(values: [night.end]) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute(), anchor: .topTrailing)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisValueLabel()
                    AxisGridLine().foregroundStyle(SleepStyle.hairline)
                }
            }
            .environment(\.locale, .swedish)
            .frame(height: night.hasStages ? 170 : 90)
            .accessibilityLabel(timelineDescription(night))

            if !night.hasStages {
                Text("Bara total sömntid finns för den här natten.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .sleepPanel()
    }

    /// A night without stages draws its sleep in one lane.
    private func lane(_ stage: SleepStage, hasStages: Bool) -> SleepStage {
        hasStages || stage == .awake ? stage : .unspecified
    }

    private func stagesPanel(_ night: SleepNight) -> some View {
        let stages: [SleepStage] = [.deep, .light, .rem, .awake]
        let total = stages.reduce(0) { $0 + night.duration($1) } + max(0, night.awake - night.duration(.awake))
        func time(_ stage: SleepStage) -> TimeInterval { stage == .awake ? night.awake : night.duration(stage) }
        return VStack(alignment: .leading, spacing: 12) {
            sectionLabel("Stadier")
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(stages, id: \.self) { stage in
                        Rectangle()
                            .fill(SleepStyle.color(stage))
                            .frame(width: max(0, (proxy.size.width - 6) * time(stage) / max(total, 1)))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))

            VStack(spacing: 0) {
                ForEach(Array(stages.enumerated()), id: \.element) { position, stage in
                    if position > 0 { Divider() }
                    HStack {
                        RoundedRectangle(cornerRadius: 2).fill(SleepStyle.color(stage)).frame(width: 10, height: 10)
                        Text(stage.title)
                            .font(.subheadline)
                        Spacer()
                        Text(SleepNights.duration(time(stage)))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Text("\(Int((time(stage) / max(total, 1) * 100).rounded())) %")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .sleepPanel()
    }

    private func factorsPanel(_ score: SleepScore) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionLabel("Poängfaktorer")
                .padding(.bottom, 6)
            ForEach(Array(score.factors.enumerated()), id: \.element.id) { position, factor in
                if position > 0 { Divider() }
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(factor.title)
                            .font(.subheadline.weight(.semibold))
                        Text(factor.value)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Text(factor.rating)
                        .font(.subheadline)
                        .foregroundStyle(SleepStyle.scoreColor(factor.share))
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
            }
        }
        .sleepPanel()
    }

    /// The body during the night, from the measurements taken between falling asleep and waking.
    @ViewBuilder
    private func bodyPanel(_ night: SleepNight) -> some View {
        let window = night.start...night.end
        let pulse = health.pulse(from: night.start, to: night.end.addingTimeInterval(0.001)).map(\.bpm)
        let candidates: [(title: String, value: String, detail: String?)?] = [
            pulse.isEmpty ? nil : ("Puls", "\(Int(mean(pulse).rounded())) slag/min",
                                   "lägst \(Int((pulse.min() ?? 0).rounded()))"),
            nightly("hrv", window).map { ("HRV", "\(Int($0.rounded())) ms", nil) },
            nightly("respiratory-rate", window).map { ("Andning", "\($0.formatted(.number.precision(.fractionLength(1)).locale(.swedish))) /min", nil) },
            nightly("oxygen", window).map { ("Syremättnad", "\(Int(($0 * 100).rounded())) %", nil) }
        ]
        let vitals = candidates.compactMap { $0 }
        if !vitals.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Under natten")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                         count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                    ForEach(vitals, id: \.title) { vital in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(vital.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(vital.value)
                                .font(.headline)
                                .monospacedDigit()
                            if let detail = vital.detail {
                                Text(detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(SleepStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .sleepPanel()
        }
    }

    private func nightly(_ id: String, _ window: ClosedRange<Date>) -> Double? {
        let values = (health.metricHistory[id] ?? []).filter { window.contains($0.date) }.compactMap(\.numericValue)
        return values.isEmpty ? nil : mean(values)
    }

    // MARK: Several nights

    private var spanPage: some View {
        let start = calendar.date(byAdding: .day, value: -(span.nights - 1), to: calendar.startOfDay(for: .now)) ?? .now
        let shown = nights.filter { $0.wakeDay >= start }
        let scores = shown.compactMap { SleepScore.make($0)?.total }
        let asleep = shown.map(\.asleep)
        let enough = scores.filter { $0 == 100 }.count
        let withStages = shown.filter(\.hasStages)
        let deepShare = withStages.isEmpty ? nil : mean(withStages.map { $0.duration(.deep) / max($0.asleep, 1) })
        let remShare = withStages.isEmpty ? nil : mean(withStages.map { $0.duration(.rem) / max($0.asleep, 1) })

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(asleep.isEmpty ? "—" : SleepNights.duration(mean(asleep)))
                            .font(.system(size: 30, weight: .semibold))
                            .monospacedDigit()
                        Text("snitt per natt")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !scores.isEmpty {
                            Text("\(enough) av \(scores.count) nätter når sömnmålet")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(enough == scores.count ? KostPalette.good : .secondary)
                                .monospacedDigit()
                                .padding(.top, 2)
                        }
                    }
                    Spacer()
                    if !scores.isEmpty {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Int(mean(scores.map(Double.init)).rounded()))")
                                .font(.title2.weight(.semibold))
                                .monospacedDigit()
                            Text("snittpoäng")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)

                spanChart(shown)
                legend
            }
            .sleepPanel()

            remAveragePanel(shown, period: span.title)

            if deepShare != nil || remShare != nil {
                HStack(spacing: 10) {
                    if let deepShare { shareTile("Djupsömn", deepShare, .deep) }
                    if let remShare { shareTile("REM", remShare, .rem) }
                }
            }

            if span != .year {
                nightList(shown)
            }
        }
    }

    private func remAveragePanel(_ nights: [SleepNight], period: String) -> some View {
        let average = SleepScore.remAverage(nights)
        return VStack(alignment: .leading, spacing: 8) {
            sectionLabel("REMavg")
            HStack(alignment: .firstTextBaseline) {
                Text(average.map { SleepNights.duration($0.seconds) } ?? "—")
                    .font(.title2.weight(.semibold)).monospacedDigit()
                Spacer()
                Text("Mål: 2 tim/natt")
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            if let average {
                ProgressView(value: min(1, average.seconds / SleepScore.remGoal))
                    .tint(SleepStyle.color(.rem))
                Text("\(period) · \(average.count) av \(nights.count) registrerade nätter med sömnstadier")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Inga REM-mätningar för perioden ännu.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .sleepPanel()
    }

    /// Hours per stage, one bar a night; a year as the average night of each month.
    private func spanChart(_ shown: [SleepNight]) -> some View {
        struct Bar: Identifiable {
            let date: Date
            let stage: SleepStage
            let hours: Double
            var id: String { "\(date.timeIntervalSince1970)-\(stage.rawValue)" }
        }
        let stages: [SleepStage] = [.deep, .light, .rem, .unspecified, .awake]
        let bars: [Bar]
        if span == .year {
            let months = Dictionary(grouping: shown) { calendar.dateInterval(of: .month, for: $0.wakeDay)?.start ?? $0.wakeDay }
            bars = months.flatMap { month, nights in
                stages.map { stage in
                    Bar(date: month, stage: stage,
                        hours: mean(nights.map { (stage == .awake ? $0.awake : $0.duration(stage)) / 3600 }))
                }
            }
        } else {
            bars = shown.flatMap { night in
                stages.map { stage in
                    Bar(date: night.wakeDay, stage: stage, hours: (stage == .awake ? night.awake : night.duration(stage)) / 3600)
                }
            }
        }
        return Chart {
            ForEach(bars.filter { $0.hours > 0 }) { bar in
                BarMark(x: .value("Natt", bar.date, unit: span == .year ? .month : .day),
                        y: .value("Timmar", bar.hours), width: .ratio(span == .month ? 0.7 : 0.55))
                    .foregroundStyle(by: .value("Stadium", bar.stage.title))
            }
            RuleMark(y: .value("8 tim", 8))
                .foregroundStyle(SleepStyle.ink.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .top, alignment: .trailing, spacing: 2) {
                    Text("8 tim").font(.caption2).foregroundStyle(.secondary)
                }
        }
        .chartForegroundStyleScale(domain: stages.map(\.title), range: stages.map { SleepStyle.color($0) })
        .chartLegend(.hidden)
        .chartXAxis {
            switch span {
            case .week:
                AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true) }
            case .month:
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
            default:
                AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow), centered: true) }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 4, 8]) { _ in
                AxisValueLabel()
                AxisGridLine().foregroundStyle(SleepStyle.hairline)
            }
        }
        .environment(\.locale, .swedish)
        .frame(height: 180)
        .accessibilityLabel("Sömn per natt, \(span.title)")
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([SleepStage.deep, .light, .rem, .awake], id: \.self) { stage in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(SleepStyle.color(stage)).frame(width: 8, height: 8)
                    Text(stage.title).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func shareTile(_ title: String, _ share: Double, _ stage: SleepStage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(Int((share * 100).rounded())) %")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(SleepStyle.color(stage).opacity(0.15))
                    Rectangle().fill(SleepStyle.color(stage)).frame(width: proxy.size.width * min(share / 0.3, 1))
                }
            }
            .frame(height: 4)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            Text("av sömnen i snitt")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .sleepPanel()
        .accessibilityElement(children: .combine)
    }

    /// Each night with its time and score; a tap opens it.
    private func nightList(_ shown: [SleepNight]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("Nätter")
                .padding(.bottom, 6)
            ForEach(Array(shown.enumerated()), id: \.element.id) { position, night in
                if position > 0 { Divider() }
                Button {
                    shownNight = night.wakeDay
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { span = .night }
                } label: {
                    HStack {
                        Text(SleepNights.name(wakeDay: night.wakeDay, calendar: calendar).capitalizedFirst)
                            .font(.subheadline)
                        Spacer()
                        Text(SleepNights.duration(night.asleep))
                            .font(.subheadline)
                            .monospacedDigit()
                        if let score = SleepScore.make(night) {
                            Text("\(score.total)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(SleepStyle.scoreColor(Double(score.total) / 100))
                                .frame(width: 32, alignment: .trailing)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .sleepPanel()
    }

    // MARK: Pieces

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(.swedish))
    }

    private func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    private func timelineDescription(_ night: SleepNight) -> String {
        guard night.hasStages else { return "Sömn \(SleepNights.duration(night.asleep)), vaken \(SleepNights.duration(night.awake))" }
        return [SleepStage.deep, .light, .rem].map { "\($0.title) \(SleepNights.duration(night.duration($0)))" }
            .joined(separator: ", ") + ", vaken \(SleepNights.duration(night.awake))"
    }
}

private enum SleepStyle {
    static let page = Color(red: 0.955, green: 0.958, blue: 0.966)
    static let ink = Color(red: 0.12, green: 0.13, blue: 0.16)
    static let hairline = Color.black.opacity(0.08)

    static func color(_ stage: SleepStage) -> Color {
        switch stage {
        case .deep: Color(red: 0.16, green: 0.24, blue: 0.55)
        case .light: Color(red: 0.42, green: 0.60, blue: 0.90)
        case .rem: Color(red: 0.56, green: 0.36, blue: 0.80)
        case .awake: Color(red: 0.90, green: 0.50, blue: 0.42)
        case .unspecified: Color(red: 0.32, green: 0.42, blue: 0.72)
        }
    }

    /// Muted green to amber to red for how much of a factor a night earned.
    static func scoreColor(_ share: Double) -> Color {
        switch share {
        case 0.7...: Color(red: 0.13, green: 0.52, blue: 0.36)
        case 0.45..<0.7: Color(red: 0.78, green: 0.52, blue: 0.12)
        default: Color(red: 0.78, green: 0.26, blue: 0.22)
        }
    }
}

private extension Locale {
    static let swedish = Locale(identifier: "sv_SE")
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

private extension View {
    func sleepPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(SleepStyle.hairline) }
    }
}
