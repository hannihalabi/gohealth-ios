import SwiftUI

/**
 REM in a panel of its own on Sömn: the week's average first, then the seven nights as columns built of their periods of
 REM, the first at the bottom, against the least time and the goal; and under them how large a share of the sleep it was,
 the longest without a break and the number of periods. A tap on a night shows that night alone.
 */
struct SleepRemPanel: View {
    /// Seven days in order, each with the night that ended that morning, nil where none was recorded.
    let days: [(date: Date, night: SleepNight?)]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: Date?
    @State private var grown = false
    @State private var showsAbout = false

    private static var color: Color { SleepPalette.color(SleepStage.rem) }
    private static var light: Color { SleepPalette.light(SleepGoal.rem) }
    private static var chart: CGFloat { 148 }

    var body: some View {
        let week = RemSleep(mean: days.compactMap(\.night))
        let chosen = days.first { $0.date == picked }?.night.flatMap { RemSleep($0) }
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                SleepSectionLabel(title: "REM-sömn")
                Spacer()
                Button { showsAbout = true } label: {
                    Image(systemName: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 32, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Om REM-sömn")
            }
            .frame(height: 16)
            if let week {
                headline(chosen ?? week, night: chosen == nil ? nil : picked)
                columns
                HStack(alignment: .top, spacing: 6) {
                    ForEach(RemMark.allCases) { mark in ring(mark, chosen ?? week) }
                }
            } else {
                Text("Sömnstadier saknas")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
        .onAppear { if reduceMotion { grown = true } else { DispatchQueue.main.async { grown = true } } }
        .onChange(of: days.last?.date) { picked = nil }
        .sheet(isPresented: $showsAbout) { RemAboutView() }
    }

    // MARK: The average, or the chosen night

    private func headline(_ rem: RemSleep, night: Date?) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            Text(SleepNights.duration(rem.seconds))
                .font(.system(size: 40, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                (night == nil ? Text("REM") + Text("avg").font(.system(size: 11, weight: .semibold)).baselineOffset(-4) : Text("REM"))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Self.color)
                Text(night.map { SleepNights.name(wakeDay: $0, calendar: .current) } ?? "\(rem.nights) nätter")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("REM \(night == nil ? "i genomsnitt, \(rem.nights) nätter" : "den natten"): \(SleepNights.duration(rem.seconds)), mål 2 timmar")
    }

    // MARK: The nights

    private var columns: some View {
        let nights = days.map { day in (date: day.date, periods: day.night.map(RemSleep.periods) ?? []) }
        let most = nights.map { $0.periods.reduce(0, +) }.max() ?? 0
        let top = max(most * 1.06, RemSleep.goal * 1.12)
        func height(_ seconds: TimeInterval) -> CGFloat { Self.chart * CGFloat(seconds / top) }
        return VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 0) {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(nights.enumerated()), id: \.element.date) { index, night in
                        column(night.periods, picked: picked == night.date, height: height)
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.chart, alignment: .bottom)
                            .opacity(picked == nil || picked == night.date ? 1 : 0.35)
                            .scaleEffect(y: grown ? 1 : 0.02, anchor: .bottom)
                            .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.8).delay(Double(index) * 0.06), value: grown)
                            .contentShape(Rectangle())
                            .onTapGesture { pick(night.date, measured: !night.periods.isEmpty) }
                    }
                }
                .background(alignment: .bottom) {
                    // From the least time to the goal.
                    Rectangle()
                        .fill(Self.color.opacity(0.08))
                        .frame(height: height(RemSleep.goal) - height(RemSleep.least))
                        .padding(.bottom, height(RemSleep.least))
                }
                .overlay(alignment: .bottom) {
                    Path { path in
                        path.move(to: .zero)
                        path.addLine(to: CGPoint(x: 1000, y: 0))
                    }
                    .stroke(GoalStyle.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(height: 1)
                    .clipped()
                    .padding(.bottom, height(RemSleep.goal))
                    .allowsHitTesting(false)
                }
                ZStack(alignment: .bottomTrailing) {
                    Text("2 t").padding(.bottom, height(RemSleep.goal) - 6)
                    Text("1,5 t").padding(.bottom, height(RemSleep.least) - 6)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
            }
            .frame(height: Self.chart, alignment: .bottom)
            HStack(spacing: 8) {
                ForEach(days, id: \.date) { day in
                    Text(day.date.formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: "sv_SE"))))
                        .font(.caption2.weight(picked == day.date ? .bold : .medium))
                        .foregroundStyle(picked == day.date ? AnyShapeStyle(GoalStyle.ink) : AnyShapeStyle(.secondary))
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.trailing, 30)
        }
        .accessibilityRepresentation {
            VStack {
                ForEach(days, id: \.date) { day in
                    if let night = day.night, let rem = RemSleep(night) {
                        Button("\(SleepNights.spokenName(wakeDay: day.date, calendar: .current)): REM \(SleepNights.duration(rem.seconds))") {
                            pick(day.date, measured: true)
                        }
                        .accessibilityAddTraits(picked == day.date ? .isSelected : [])
                    }
                }
            }
        }
    }

    /// A night's periods on top of each other, the first at the bottom; on the chosen night with their minutes.
    private func column(_ periods: [TimeInterval], picked: Bool, height: @escaping (TimeInterval) -> CGFloat) -> some View {
        VStack(spacing: 2) {
            if periods.isEmpty {
                Capsule().fill(GoalStyle.ink.opacity(0.10)).frame(height: 3)
            }
            ForEach(Array(periods.enumerated().reversed()), id: \.offset) { index, period in
                let tall = max(height(period) - 2, 2)
                let depth = periods.count < 2 ? 1 : Double(index) / Double(periods.count - 1)
                RoundedRectangle(cornerRadius: min(5, tall / 2), style: .continuous)
                    .fill(Self.light.opacity(1 - depth))
                    .background(Self.color.opacity(0.35 + 0.65 * depth), in: RoundedRectangle(cornerRadius: min(5, tall / 2), style: .continuous))
                    .frame(height: tall)
                    .overlay {
                        if picked && tall >= 12 {
                            Text("\(Int((period / 60).rounded()))")
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
            }
        }
        .frame(maxWidth: 30)
    }

    private func pick(_ date: Date, measured: Bool) {
        guard measured else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { picked = picked == date ? nil : date }
    }

    // MARK: What makes it good

    private func ring(_ mark: RemMark, _ rem: RemSleep) -> some View {
        let progress = mark.progress(rem)
        return VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Self.color.opacity(0.12), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: grown ? progress : 0)
                    .stroke(LinearGradient(colors: [Self.light, Self.color], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.9), value: grown)
                Text(mark.text(rem))
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 9)
            }
            .frame(width: 66, height: 66)
            VStack(spacing: 1) {
                Text(mark.title)
                    .font(.caption.weight(.semibold))
                Text(mark.goal)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(mark.title): \(mark.text(rem)), \(mark.goal)\(progress >= 1 ? ", nått" : "")")
    }
}

/// Where the marks for REM come from.
private struct RemAboutView: View {
    @Environment(\.dismiss) private var dismiss

    private struct Item: Identifiable {
        let title: String
        let text: String
        var source: (name: String, link: String)? = nil
        var id: String { title }
    }

    private let items = [
        Item(title: "Av sömnen", text: "21–30 % REM räknas som god sömn hos vuxna. Mer är inte alltid bättre.",
             source: ("National Sleep Foundation, 2017", "https://doi.org/10.1016/j.sleh.2016.11.006")),
        Item(title: "Tid", text: "Det finns ingen officiell gräns i minuter. Med de sju timmars sömn som vuxna minst rekommenderas blir 21–30 % ungefär 1,5–2 timmar. GoHealths mål är 2 timmar.",
             source: ("American Academy of Sleep Medicine, 2015", "https://pubmed.ncbi.nlm.nih.gov/25979105/")),
        Item(title: "I sträck", text: "REM utan avbrott har kopplats till att känslor lugnar sig över natten. Forskningen anger ingen gräns. 30 minuter är GoHealths eget mål.",
             source: ("Wassing m.fl., Current Biology, 2019", "https://doi.org/10.1016/j.cub.2019.06.034")),
        Item(title: "REM-pass", text: "En natt har oftast fyra till fem sömncykler. REM-passen blir längre mot morgonen, så en kort natt tar mest av REM-sömnen.",
             source: ("StatPearls, Sleep Stages", "https://www.ncbi.nlm.nih.gov/books/NBK526132/")),
        Item(title: "Inte en medicinsk bedömning", text: "Klockan uppskattar sömnstadierna och kan ta fel, så se till veckan mer än till en enskild natt."),
    ]

    var body: some View {
        NavigationStack {
            List(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.subheadline.weight(.semibold))
                    Text(item.text).font(.footnote).foregroundStyle(.secondary)
                    if let source = item.source, let url = URL(string: source.link) {
                        Link(source.name, destination: url).font(.caption)
                    }
                }
                .padding(.vertical, 2)
            }
            .navigationTitle("REM-sömn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Klar") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
