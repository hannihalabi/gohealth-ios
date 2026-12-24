import SwiftUI

/**
 Sömn, laid out as Fysisk aktivitet: the sleeping brain with one night's stages on it, which plays the night; the night's
 three goals (time asleep, REM and little time awake) as columns; a calendar of nights, where a tap shows a night's score;
 and the year as a wheel of months. Alla nätter has the last week, four weeks and year as bars, with every night in a
 list. Everything comes from Apple Health on this iPhone; Garmin's own score, stress and Body Battery are not shared
 there.
 */
struct SleepDetailView: View {
    @ObservedObject var health: HealthStore
    var isBeta = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The wake day of the night shown; the latest when nil.
    @State private var shownNight: Date?
    /// 0 to 1 as the goals' columns rise when the page opens.
    @State private var grown: CGFloat = 0
    /// Whether the panels further down are in place.
    @State private var settled = false
    @State private var calendarSelection: Date?
    /// The month the calendar shows; nil for this month.
    @State private var calendarMonth: Date?
    @State private var calendarForward = false
    /// The month chosen in the year's wheel, 1 to 12, which the calendar then shows.
    @State private var yearMonth: Int?
    /// The year in the wheel; nil for this one.
    @State private var shownYear: Int?

    private let calendar = Calendar.current
    private static var swedish: Locale { Locale(identifier: "sv_SE") }
    private static var topID: String { "top" }
    private static var nightDetailID: String { "nightDetail" }

    /// Newest first.
    private var nights: [SleepNight] { health.sleepNights }
    /// Every night's score by the morning it ended; none for a night without stages.
    private var scores: [Date: SleepScore] {
        health.keep("sleep scores") {
            Dictionary(health.sleepNights.compactMap { night in SleepScore.make(night).map { (night.wakeDay, $0) } },
                       uniquingKeysWith: { first, _ in first })
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if nights.isEmpty {
                        ContentUnavailableView("Ingen sömn registrerad", systemImage: "moon",
                                               description: Text("Sömn från Garmin visas här när den har synkats till Apple Hälsa."))
                            .padding(.top, 40)
                    } else {
                        let night = nights[index]
                        nightPanel(night)
                            .id(Self.topID)
                        goalsPanel(night)
                        if settled {
                            calendarPanel(proxy)
                            yearPanel
                            allNights(proxy)
                        }
                    }
                    if isBeta {
                        Text("Testdata")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            // A tapped night is shown whole: the page moves only as far as it must, and not at all when it already fits.
            .onChange(of: calendarSelection) { _, date in
                guard date != nil else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo(Self.nightDetailID) }
                }
            }
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle("Sömn")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard grown < 1 else { return }
            if reduceMotion { grown = 1 } else { withAnimation(.easeOut(duration: 0.8)) { grown = 1 } }
        }
        // The night comes first; the panels further down follow at once.
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            settled = true
        }
    }

    // MARK: The night

    /// The night shown: the chosen one, or this morning's. A nap this afternoon already belongs to the coming night.
    private var index: Int {
        if let shownNight, let index = nights.firstIndex(where: { $0.wakeDay == shownNight }) { return index }
        let today = calendar.startOfDay(for: .now)
        return nights.firstIndex { $0.wakeDay <= today } ?? 0
    }

    private func nightPanel(_ night: SleepNight) -> some View {
        let index = index
        return VStack(alignment: .leading, spacing: 8) {
            // Older to the left, newer to the right, as on a timeline.
            HStack {
                StepButton(symbol: "chevron.left", label: "Föregående natt", enabled: index + 1 < nights.count) { show(nights[index + 1]) }
                Spacer(minLength: 8)
                VStack(spacing: 1) {
                    Text(SleepNights.name(wakeDay: night.wakeDay, calendar: calendar).capitalizedFirst)
                        .font(.headline)
                    Text("\(SleepNights.duration(night.asleep)) sömn")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .contentTransition(.opacity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(SleepNights.spokenName(wakeDay: night.wakeDay, calendar: calendar)), \(SleepNights.duration(night.asleep)) sömn")
                Spacer(minLength: 8)
                StepButton(symbol: "chevron.right", label: "Nästa natt", enabled: index > 0) { show(nights[index - 1]) }
            }
            SleepNightView(night: night, pulse: pulse(night), vitals: vitals(night)) {
                scoreGauge(scores[night.wakeDay])
                    // Another night fills up from nothing again.
                    .id(night.wakeDay)
            }
        }
        .goalPanel()
    }

    private func show(_ night: SleepNight) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { shownNight = night.wakeDay }
    }

    /// The night's score as a small gauge, a third for each goal, as the day's on Fysisk aktivitet.
    private func scoreGauge(_ score: SleepScore?) -> some View {
        RisingGauge(arcs: arcs(score), lineWidth: 6) { value in
            // The parts add up to the score but for the rounding, which never makes a goal that is missed a hundred.
            Text(score.map { "\(min(Int(value.rounded()), $0.total))" } ?? "–")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: 62, height: 62)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.map { "Sömnpoäng \($0.total) av 100, \($0.rating)" } ?? "Ingen sömnpoäng")
    }

    private func arcs<Center: View>(_ score: SleepScore?) -> [IndexGauge<Center>.Arc] {
        (score?.factors ?? []).map { .init(color: SleepPalette.color($0.goal), value: $0.share * 100 / Double(SleepGoal.allCases.count)) }
    }

    private func pulse(_ night: SleepNight) -> [PulseSample] {
        health.keep("night pulse \(night.wakeDay.timeIntervalSince1970)") {
            health.pulse(from: night.start, to: night.end.addingTimeInterval(0.001))
        }
    }

    /// The body during the night, from the measurements taken between falling asleep and waking.
    private func vitals(_ night: SleepNight) -> [SleepVital] {
        let window = night.start...night.end
        func nightly(_ id: String) -> Double? {
            health.keep("night \(id) \(night.wakeDay.timeIntervalSince1970)") {
                mean((health.metricHistory[id] ?? []).filter { window.contains($0.date) }.compactMap(\.numericValue))
            }
        }
        let pulse = pulse(night).map(\.bpm)
        var vitals: [SleepVital] = []
        if let average = mean(pulse), let lowest = pulse.min() {
            vitals.append(SleepVital(title: "Puls · lägst \(Int(lowest.rounded()))", value: "\(Int(average.rounded()))", unit: "slag/min",
                                     symbol: "heart.fill", color: BalancePalette.restingHeartRate))
        }
        if let hrv = nightly("hrv") {
            vitals.append(SleepVital(title: "HRV", value: "\(Int(hrv.rounded()))", unit: "ms", symbol: "waveform.path.ecg", color: BalancePalette.recovery))
        }
        if let breathing = nightly("respiratory-rate") {
            vitals.append(SleepVital(title: "Andning", value: breathing.formatted(.number.precision(.fractionLength(1)).locale(Self.swedish)), unit: "/min",
                                     symbol: "lungs.fill", color: SleepPalette.color(.light)))
        }
        if let oxygen = nightly("oxygen") {
            vitals.append(SleepVital(title: "Syremättnad", value: "\(Int(((oxygen > 1 ? oxygen / 100 : oxygen) * 100).rounded()))", unit: "%",
                                     symbol: "drop.fill", color: BalancePalette.steps))
        }
        return vitals
    }

    private func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    // MARK: The goals

    /// The night's three goals as columns, as Dagens mål, and under them the REM of the last seven nights.
    private func goalsPanel(_ night: SleepNight) -> some View {
        let score = scores[night.wakeDay]
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Nattens mål")
                Spacer()
                Text(score == nil ? "Sömnstadier saknas" : "GoHealth-sömnpoäng")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text(score.map { "\($0.total) %" } ?? "—")
                    .font(.system(size: 40, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let score {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(score.reached) av \(score.factors.count)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Text("mål nådda")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let score {
                    Text(score.rating)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(SleepPalette.score(score.total))
                }
            }
            .accessibilityElement(children: .combine)

            HStack(alignment: .top, spacing: 6) {
                ForEach(SleepGoal.allCases) { goal in
                    let seconds = goal.seconds(night)
                    GoalPillar(symbol: SleepPalette.symbol(goal), title: goal.title, progress: seconds.map(goal.share),
                               color: SleepPalette.color(goal), light: SleepPalette.light(goal), grown: grown,
                               value: seconds.map(SleepNights.duration) ?? "—", target: goal.words)
                        .opacity(seconds == nil ? 0.4 : 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(goal.title): \(seconds.map(SleepNights.duration) ?? "ingen mätning"), \(goal.words)")
                }
            }

            remAverage(night)
        }
        .goalPanel()
    }

    @ViewBuilder
    private func remAverage(_ night: SleepNight) -> some View {
        let start = calendar.date(byAdding: .day, value: -6, to: night.wakeDay) ?? night.wakeDay
        let week = nights.filter { $0.wakeDay >= start && $0.wakeDay <= night.wakeDay }
        if let average = SleepScore.remAverage(week) {
            SleepAverageRow(average: average.seconds, caption: average.count == week.count ? "\(week.count) nätter" : "\(average.count) av \(week.count) nätter")
                .id(night.wakeDay)
                .padding(.top, 14)
                .overlay(alignment: .top) { Rectangle().fill(GoalStyle.hairline).frame(height: 1) }
        }
    }

    // MARK: The month

    /// A whole calendar month of nights by their scores, this month first, each on the morning it ended; the arrows or a
    /// swipe go back to earlier months.
    private func calendarPanel(_ proxy: ScrollViewProxy) -> some View {
        let scores = scores
        let today = calendar.startOfDay(for: .now)
        let current = monthStart(today)
        let earliest = nights.last.map { monthStart($0.wakeDay) } ?? current
        let month = min(max(calendarMonth.map(monthStart) ?? current, earliest), current)
        let dates = BalanceLog.monthDays(of: month, calendar: calendar)
        let recorded = Set(nights.map(\.wakeDay))
        let days = dates.map { date in
            ScoreCalendar.Day(date: date, index: scores[date].map { Double($0.total) }, isFuture: date > today,
                              missing: recorded.contains(date) ? "sömnstadier saknas" : "ingen mätning")
        }
        let mean = SleepMean(dates.filter { $0 <= today }.compactMap { scores[$0] })
        let title = month.formatted(.dateTime.month(.wide).year().locale(Self.swedish)).capitalizedFirst

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Sömnkalender")
                Spacer()
                HStack(spacing: 3) {
                    Text("Lägre")
                    ForEach(BalancePalette.heatSteps, id: \.self) { value in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(BalancePalette.heat(value))
                            .frame(width: 10, height: 10)
                    }
                    Text("Högre")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            HStack(alignment: .center) {
                StepButton(symbol: "chevron.left", label: "Föregående månad", enabled: month > earliest) { showMonth(month, step: -1) }
                Spacer(minLength: 8)
                VStack(spacing: 1) {
                    Text(title)
                        .font(.headline)
                        .contentTransition(.opacity)
                    Text(mean.map { "Snitt \(Int($0.total.rounded())) · \($0.green) av \($0.nights) nätter i grönt" } ?? "Ingen sömnpoäng")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                StepButton(symbol: "chevron.right", label: "Nästa månad", enabled: month < current) { showMonth(month, step: 1) }
            }
            ScoreCalendar(days: days, today: today, measure: "sömnpoäng", selection: $calendarSelection)
                .id(month)
                .transition(.asymmetric(insertion: .move(edge: calendarForward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .opacity))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24).onEnded { drag in
                        guard abs(drag.translation.width) > max(50, abs(drag.translation.height) * 1.5) else { return }
                        let step = drag.translation.width < 0 ? 1 : -1
                        if (step < 0 && month > earliest) || (step > 0 && month < current) { showMonth(month, step: step) }
                    }
                )
            if let selected = calendarSelection, monthStart(selected) == month {
                nightDetail(selected, proxy)
                    .id(Self.nightDetailID)
                    .transition(.opacity)
            }
        }
        .clipped()
        .goalPanel()
    }

    /// A night in the calendar, below it when tapped: its score as a gauge that fills up, a bar for each goal, and the way
    /// to the whole night at the top of the page.
    private func nightDetail(_ day: Date, _ proxy: ScrollViewProxy) -> some View {
        let night = nights.first { $0.wakeDay == day }
        return VStack(alignment: .leading, spacing: 12) {
            Text(SleepNights.name(wakeDay: day, calendar: calendar).capitalizedFirst)
                .font(.subheadline.weight(.semibold))
            if let night {
                if let score = scores[day] {
                    HStack(alignment: .center, spacing: 16) {
                        RisingGauge(arcs: arcs(score)) { value in
                            VStack(spacing: 0) {
                                Text("\(min(Int(value.rounded()), score.total))")
                                    .font(.system(size: 38, weight: .semibold))
                                    .monospacedDigit()
                                Text(score.rating)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SleepPalette.score(score.total))
                                Text("av 100")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(width: 142, height: 142)
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(score.factors) { goalRow($0) }
                        }
                    }
                    .id(day)
                    .accessibilityElement(children: .combine)
                } else {
                    Text("\(SleepNights.duration(night.asleep)) sömn · sömnstadier saknas")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button {
                    open(night, proxy)
                } label: {
                    HStack {
                        Label("Visa natten", systemImage: "moon.stars")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "arrow.up")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(GoalStyle.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("Ingen mätning")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    private func goalRow(_ factor: SleepScore.Factor) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(factor.goal.title)
                    .font(.caption.weight(.medium))
                Spacer(minLength: 4)
                Text(SleepNights.duration(factor.seconds))
                    .font(.caption.weight(.semibold))
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            RisingBar(share: factor.share, color: SleepPalette.color(factor.goal))
        }
    }

    /// Shows a night at the top of the page.
    private func open(_ night: SleepNight, _ proxy: ScrollViewProxy) {
        shownNight = night.wakeDay
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { proxy.scrollTo(Self.topID, anchor: .top) }
    }

    private func showMonth(_ month: Date, step: Int) {
        guard let next = calendar.date(byAdding: .month, value: step, to: month) else { return }
        calendarForward = step > 0
        withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85)) {
            calendarMonth = next
            calendarSelection = nil
            // A month chosen in the year follows.
            if yearMonth != nil {
                yearMonth = calendar.component(.month, from: next)
                shownYear = calendar.component(.year, from: next)
            }
        }
    }

    private func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    // MARK: The year

    /// The whole year below the month: a tap on a month in the wheel also turns the calendar to it. Under the wheel the
    /// average night, for the year or the chosen month.
    private var yearPanel: some View {
        let current = calendar.component(.year, from: .now)
        // Earlier years too, once they hold a couple of months of nights.
        let years = health.keep("sleep years") {
            let scores = scores
            let first = nights.last.map { calendar.component(.year, from: $0.wakeDay) } ?? current
            return (min(first, current)...current).map { SleepYear($0, scores: scores, calendar: calendar) }
                .filter { $0.year == current || ($0.mean?.nights ?? 0) >= 60 }
        }
        let position = years.firstIndex { $0.year == shownYear } ?? years.count - 1
        let year = years[position]
        let mean = yearMonth.flatMap { number in year.months.first { $0.number == number }?.mean } ?? year.mean
        let choice = Binding<Int?>(get: { yearMonth }, set: { chooseMonth($0, in: year) })

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Sömnår")
                Spacer()
                HStack(spacing: 4) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 0.5))
                        path.addLine(to: CGPoint(x: 14, y: 0.5))
                    }
                    .stroke(GoalStyle.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                    .frame(width: 14, height: 1)
                    Text("\(SleepMean.green)")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            ZStack(alignment: .top) {
                YearWheel(year: year.year, months: year.months.map { month in
                    YearWheel.Month(number: month.number, start: month.start, total: month.mean?.total, green: month.mean?.green ?? 0,
                                    slices: SleepGoal.allCases.map { goal in
                                        ((month.mean?.shares[goal] ?? 0) * 100 / Double(SleepGoal.allCases.count), SleepPalette.color(goal))
                                    })
                }, total: year.mean?.total, green: year.mean?.green ?? 0, unit: "nätter", limit: Double(SleepMean.green), selection: choice)
                    .id(year.year)
                if years.count > 1 {
                    HStack {
                        StepButton(symbol: "chevron.left", label: "Föregående år", enabled: position > 0) { showYear(years[position - 1].year) }
                        Spacer()
                        StepButton(symbol: "chevron.right", label: "Nästa år", enabled: position + 1 < years.count) { showYear(years[position + 1].year) }
                    }
                }
            }
            .frame(maxWidth: 360)
            .frame(maxWidth: .infinity)
            HStack(alignment: .top, spacing: 6) {
                ForEach(SleepGoal.allCases) { goal in
                    VStack(spacing: 2) {
                        Image(systemName: SleepPalette.symbol(goal))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(SleepPalette.color(goal))
                            .frame(height: 14)
                        Text(mean?.seconds[goal].map(SleepNights.duration) ?? "—")
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(goal.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .goalPanel()
    }

    private func chooseMonth(_ number: Int?, in year: SleepYear) {
        yearMonth = number
        guard let start = year.months.first(where: { $0.number == number })?.start else { return }
        let shown = monthStart(calendarMonth ?? .now)
        guard start != shown else { return }
        calendarForward = start > shown
        calendarMonth = start
        calendarSelection = nil
    }

    private func showYear(_ year: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            shownYear = year
            yearMonth = nil
        }
    }

    // MARK: All nights

    private func allNights(_ proxy: ScrollViewProxy) -> some View {
        NavigationLink {
            SleepNightsView(nights: nights, scores: scores) { open($0, proxy) }
                .toolbar(.visible, for: .navigationBar)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(BalancePalette.sleep, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Alla nätter")
                        .font(.subheadline.weight(.semibold))
                    Text("7 nätter, 4 veckor och 1 år")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .goalPanel()
    }

    private func sectionLabel(_ title: String) -> some View { SleepSectionLabel(title: title) }
}

/// The small heading of a panel.
struct SleepSectionLabel: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// REMavg: the average REM of a stretch of nights against its goal.
struct SleepAverageRow: View {
    let average: TimeInterval
    /// The nights it is made of.
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                (Text("REM") + Text("avg").font(.system(size: 9, weight: .semibold)).baselineOffset(-3))
                    .font(.footnote.weight(.semibold))
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(SleepNights.duration(average))
                    .font(.subheadline.weight(.semibold))
                Text(SleepGoal.rem.words)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            RisingBar(share: SleepGoal.rem.share(average), color: SleepPalette.color(SleepStage.rem))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("REM i genomsnitt, \(caption): \(SleepNights.duration(average)), \(SleepGoal.rem.words)")
    }
}

extension SleepGoal {
    /// The goal in words.
    var words: String {
        switch self {
        case .asleep: "mål 7 tim"
        case .rem: "mål 2 tim"
        case .awake: "under 30 min"
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
