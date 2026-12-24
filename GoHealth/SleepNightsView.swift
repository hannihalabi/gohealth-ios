import Charts
import SwiftUI

/// Alla nätter: the last 7 nights, 4 weeks or year as bars of their stages, with the averages, the shares of deep sleep
/// and REM, and every night in a list. A tap on a night shows it on Sömn.
struct SleepNightsView: View {
    /// Newest first.
    let nights: [SleepNight]
    let scores: [Date: SleepScore]
    let open: (SleepNight) -> Void

    private enum Span: String, CaseIterable, Identifiable {
        case week, month, year
        var id: Self { self }
        var title: String {
            switch self {
            case .week: "7 nätter"
            case .month: "4 veckor"
            case .year: "1 år"
            }
        }
        var nights: Int {
            switch self {
            case .week: 7
            case .month: 28
            case .year: 365
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var span = Span.week
    private let calendar = Calendar.current

    var body: some View {
        let start = calendar.date(byAdding: .day, value: -(span.nights - 1), to: calendar.startOfDay(for: .now)) ?? .now
        let shown = nights.filter { $0.wakeDay >= start }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                picker
                summary(shown)
                if let average = SleepScore.remAverage(shown) {
                    SleepAverageRow(average: average.seconds,
                                    caption: average.count == shown.count ? "\(shown.count) nätter" : "\(average.count) av \(shown.count) nätter")
                        .id(span)
                        .goalPanel()
                }
                shares(shown)
                if span != .year { list(shown) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle("Alla nätter")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var picker: some View {
        HStack(spacing: 0) {
            ForEach(Span.allCases) { option in
                let selected = option == span
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { span = option }
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? GoalStyle.ink : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(.white)
                                    .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func summary(_ shown: [SleepNight]) -> some View {
        let mean = SleepMean(shown.compactMap { scores[$0.wakeDay] })
        let full = shown.filter { scores[$0.wakeDay]?.total == 100 }.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(shown.isEmpty ? "—" : SleepNights.duration(average(shown.map(\.asleep))))
                        .font(.system(size: 30, weight: .semibold))
                        .monospacedDigit()
                    Text("snitt per natt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let mean {
                        Text("\(full) av \(mean.nights) nätter når sömnmålet")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(full == mean.nights ? KostPalette.good : .secondary)
                            .monospacedDigit()
                            .padding(.top, 2)
                    }
                }
                Spacer()
                if let mean {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(Int(mean.total.rounded()))")
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Text("snittpoäng")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            chart(shown)
            legend
        }
        .goalPanel()
    }

    /// Hours per stage, one bar a night; a year as the average night of each month.
    private func chart(_ shown: [SleepNight]) -> some View {
        struct Bar: Identifiable {
            let date: Date
            let stage: SleepStage
            let hours: Double
            var id: String { "\(date.timeIntervalSince1970)-\(stage.rawValue)" }
        }
        let stages: [SleepStage] = [.deep, .light, .rem, .unspecified, .awake]
        func hours(_ night: SleepNight, _ stage: SleepStage) -> Double {
            (stage == .awake ? night.awake : night.duration(stage)) / 3600
        }
        let bars: [Bar]
        if span == .year {
            let months = Dictionary(grouping: shown) { calendar.dateInterval(of: .month, for: $0.wakeDay)?.start ?? $0.wakeDay }
            bars = months.flatMap { month, nights in
                stages.map { stage in Bar(date: month, stage: stage, hours: average(nights.map { hours($0, stage) })) }
            }
        } else {
            bars = shown.flatMap { night in
                stages.map { stage in Bar(date: night.wakeDay, stage: stage, hours: hours(night, stage)) }
            }
        }
        return Chart {
            ForEach(bars.filter { $0.hours > 0 }) { bar in
                BarMark(x: .value("Natt", bar.date, unit: span == .year ? .month : .day),
                        y: .value("Timmar", bar.hours), width: .ratio(span == .month ? 0.7 : 0.55))
                    .foregroundStyle(by: .value("Stadium", bar.stage.title))
            }
            RuleMark(y: .value("7 tim", 7))
                .foregroundStyle(GoalStyle.ink.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .top, alignment: .trailing, spacing: 2) {
                    Text("7 tim").font(.caption2).foregroundStyle(.secondary)
                }
        }
        .chartForegroundStyleScale(domain: stages.map(\.title), range: stages.map { SleepPalette.color($0) })
        .chartLegend(.hidden)
        .chartXAxis {
            switch span {
            case .week:
                AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true) }
            case .month:
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
            case .year:
                AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow), centered: true) }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 4, 8]) { _ in
                AxisValueLabel()
                AxisGridLine().foregroundStyle(GoalStyle.hairline)
            }
        }
        .environment(\.locale, Locale(identifier: "sv_SE"))
        .frame(height: 180)
        .accessibilityLabel("Sömn per natt, \(span.title)")
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([SleepStage.deep, .light, .rem, .awake], id: \.self) { stage in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(SleepPalette.color(stage)).frame(width: 8, height: 8)
                    Text(stage.title).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func shares(_ shown: [SleepNight]) -> some View {
        let staged = shown.filter(\.hasStages)
        if !staged.isEmpty {
            HStack(spacing: 10) {
                ForEach([SleepStage.deep, .rem], id: \.self) { stage in
                    let share = average(staged.map { $0.duration(stage) / max($0.asleep, 1) })
                    VStack(alignment: .leading, spacing: 6) {
                        Text(stage == .deep ? "Djupsömn" : "REM")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(Int((share * 100).rounded())) %")
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                        RisingBar(share: min(share / 0.3, 1), color: SleepPalette.color(stage))
                        Text("av sömnen i snitt")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .goalPanel()
                    .accessibilityElement(children: .combine)
                }
            }
            .id(span)
        }
    }

    /// Each night with its time and score; a tap opens it.
    private func list(_ shown: [SleepNight]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SleepSectionLabel(title: "Nätter")
                .padding(.bottom, 6)
            ForEach(Array(shown.enumerated()), id: \.element.id) { position, night in
                if position > 0 { Divider() }
                Button {
                    open(night)
                    dismiss()
                } label: {
                    HStack {
                        Text(SleepNights.name(wakeDay: night.wakeDay, calendar: calendar).capitalizedFirst)
                            .font(.subheadline)
                        Spacer()
                        Text(SleepNights.duration(night.asleep))
                            .font(.subheadline)
                            .monospacedDigit()
                        if let score = scores[night.wakeDay] {
                            Text("\(score.total)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(SleepPalette.score(score.total))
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
        .goalPanel()
    }

    private func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
