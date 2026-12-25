import Charts
import SwiftUI

/**
 Aktivitet in three parts, side by side: a swipe or a tap on the name turns to the next. Fysisk aktivitet opens with the
 heart and the lungs with the day's pulse, HRV, breathing, VO₂ max and oxygen on them, and the day's goals as one gauge;
 then today's goals for steps, energy, distance, pulse minutes and training; Träning, sessions to do at home; a calendar
 of active days, where a tap on a day shows its activity index; and the year as a wheel of months. A tap on a goal's
 column opens a page of its own with the streak and personal bests.
 Återhämtning has no goals, since it is nothing one does: the brain with what the watch measured, and this morning's
 recovery as a gauge that opens HRV, resting pulse and sleep; the latest night, HRV and LPₘ, each with a page of its own;
 a calendar of the month and the year as a wheel of months.
 Grounding is an extra: its brain, today's sound and all the sounds.
 */
struct ActivityDashboard<History: View>: View {
    enum Segment: String, CaseIterable {
        case physical = "Fysisk aktivitet"
        case recovery = "Återhämtning"
        case grounding = "Grounding"
    }

    @ObservedObject var health: HealthStore
    var isBeta = false
    /// For the pulse zones and the highest pulse the heart manages; 40 when the profile has none.
    var age: Int? = nil
    var refresh: () async -> Void = {}
    @ViewBuilder var history: (HealthReading) -> History

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isFrontTab) private var isFrontTab
    @SceneStorage("activitySegment") private var segment = Segment.physical
    @SceneStorage("activityPeriod") private var period = BalancePeriod.week
    /// The way the pages last turned, and where on them a swipe belongs to a calendar instead.
    @State private var segmentForward = true
    @State private var swipeZones = SwipeZones()
    /// The part whose lower panels are in place.
    @State private var settled: Segment?
    @State private var calendarSelection: Date?
    /// The month the activity calendar shows; nil for this month.
    @State private var calendarMonth: Date?
    @State private var calendarForward = false
    /// The month chosen in the year's wheel, 1 to 12, which the calendar then shows.
    @State private var yearMonth: Int?
    /// The year in the wheel; nil for this one.
    @State private var shownYear: Int?
    @State private var timelineSelection: Date?
    /// "Om indexen" from the page behind the recovery gauge, which sits over the tab.
    @State private var showsRecoveryAbout = false
    /// 0 to 1 as today's columns rise when the page opens.
    @State private var grown: CGFloat = 0
    /// The part chosen in each hologram.
    @State private var circulationPart: CirculationMeasure?
    @State private var recoveryPart: RecoveryMeasure?
    /// Återhämtning's month and year: the month and day in the calendar, and the year and month in the wheel.
    @State private var recoveryMonth: Date?
    @State private var recoveryDay: Date?
    @State private var recoveryYear: Int?
    @State private var recoveryYearMonth: Int?

    private let calendar = Calendar.current
    private static var swedish: Locale { Locale(identifier: "sv_SE") }
    private static var dayDetailID: String { "dayDetail" }

    var body: some View {
        let log = health.keep("log \(age ?? 0)", makeLog)
        VStack(spacing: 0) {
            segmentPicker
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: 640)
            SwipePages(Segment.allCases, selection: segment, forward: segmentForward, zones: swipeZones, select: show) {
                page(segment, log)
            }
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .onAppear {
            GroundingStore.shared.use(beta: isBeta)
            if isFrontTab { rise() }
        }
        // The tap answers first with what is in view; the panels further down follow at once.
        .task(id: segment) {
            guard settled != segment else { return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { settled = segment }
        }
        .onChange(of: isFrontTab) { _, isFront in if isFront { rise() } else if !reduceMotion { grown = 0 } }
        .onChange(of: period) { timelineSelection = nil }
    }

    /// Turns to a part, the same way for a swipe and a tap.
    private func show(_ choice: Segment) {
        guard choice != segment, let from = Segment.allCases.firstIndex(of: segment),
              let to = Segment.allCases.firstIndex(of: choice) else { return }
        segmentForward = to > from
        Task { @MainActor in
            withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.3)) { segment = choice }
        }
    }

    /// One part, on a page that scrolls by itself. It is given its part, so the page that leaves keeps what it shows.
    private func page(_ part: Segment, _ log: BalanceLog) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch part {
                    case .physical:
                        circulationHero
                        goalsPanel(DailyGoal.physical)
                        if settled == part {
                            HomeTrainingPanel()
                            calendarPanel(log)
                            yearPanel(log)
                        }
                    case .recovery:
                        recoveryHero(log)
                        latestPanel(log)
                        if settled == part {
                            let results = recoveryResults(log)
                            recoveryMonthPanel(results)
                            recoveryYearPanel(results)
                        }
                    case .grounding:
                        GroundingPanel(health: health)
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
                .padding(.top, 4)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await refresh() }
            // A tapped day is shown whole: the page moves only as far as it must, and not at all when it already fits.
            .onChange(of: calendarSelection) { _, date in
                guard date != nil else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo(Self.dayDetailID) }
                }
            }
        }
    }

    /// Today's columns rise when the page opens.
    private func rise() {
        guard grown < 1 else { return }
        if reduceMotion { grown = 1 } else { withAnimation(.easeOut(duration: 0.8)) { grown = 1 } }
    }

    // MARK: Segments and period

    private var segmentPicker: some View {
        HStack(spacing: 0) {
            ForEach(Segment.allCases, id: \.self) { choice in
                let selected = choice == segment
                Button { show(choice) } label: {
                    Text(choice.rawValue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? GoalStyle.ink : .secondary)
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
                .accessibilityLabel(choice.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    /// Week or month for everything under it, with the days it covers.
    private func periodPicker(_ log: BalanceLog) -> some View {
        let window = log.window(period)
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text(period.span)
                    .font(.subheadline.weight(.semibold))
                if let first = window.first?.date, let last = window.last?.date {
                    Text("\(Self.shortDate(first))–\(Self.shortDate(last))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                ForEach(BalancePeriod.allCases) { choice in
                    let selected = choice == period
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { period = choice }
                    } label: {
                        Text(choice.title)
                            .font(.footnote.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? .white : .secondary)
                            .frame(width: 72, height: 30)
                            .background {
                                if selected { Capsule().fill(GoalStyle.ink) }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(2)
            .background(.white, in: Capsule())
            .overlay { Capsule().strokeBorder(GoalStyle.hairline) }
        }
        .padding(.horizontal, 2)
        .padding(.top, 8)
    }

    // MARK: Today

    /// First on Fysisk aktivitet: the heart and the lungs as a hologram with the day's values, and in its corner the
    /// whole day's goals as one gauge.
    private var circulationHero: some View {
        let goals = DailyGoal.physical
        var shares: [DailyGoal: Double] = [:]
        for goal in goals {
            if let value = today(goal) { shares[goal] = value / target(goal) }
        }
        let now = health.keep("circulation \(age ?? 0)", circulationNow)
        return VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                RadialGradient(colors: [GroundingPalette.accent.opacity(0.10), GroundingPalette.accent.opacity(0)],
                               center: .center, startRadius: 0, endRadius: 200)
                HeartHologram(values: now.values, vitals: now.vitals, selected: $circulationPart)
                dayGauge(goals, shares: shares)
                    .padding(.trailing, 4)
            }
            .frame(height: 300)
            .padding(.horizontal, -6)
            .padding(.vertical, -6)
            if let chosen = circulationPart {
                VStack(alignment: .leading, spacing: 8) {
                    Text(circulationText(chosen, peak: now.peak))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    measureLink(chosen) { measureDetail(chosen, value: now.values[chosen]) }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: circulationPart)
        .goalPanel()
    }

    /// Today's values for the circulation hologram, and the rhythm it moves in.
    private func circulationNow() -> (values: [CirculationMeasure: CirculationValue], vitals: CirculationVitals,
                                      peak: Double?) {
        func latest(_ key: String) -> Double? {
            (health.metricHistory[key] ?? []).filter { $0.numericValue != nil }.max { $0.date < $1.date }?.numericValue
        }
        func whole(_ value: Double?, _ unit: String) -> CirculationValue {
            CirculationValue(status: value.map { "\(Int($0.rounded())) \(unit)" } ?? "—", measured: value != nil)
        }
        let today = calendar.startOfDay(for: .now)
        let peak = health.pulse(from: today, to: .distantFuture).map(\.bpm).max()
        let minutes = self.today(.pulse)
        let resting = health.restingPulse().latest(.day, now: .now, calendar: calendar)?.value
        let vo2Max = latest("vo2-max")
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: .now) ?? today
        let breaths = (health.metricHistory["respiratory-rate"] ?? []).filter { $0.date >= weekAgo }.compactMap(\.numericValue)
        let breathing = breaths.isEmpty ? nil : breaths.reduce(0, +) / Double(breaths.count)
        let oxygen = latest("oxygen").map { $0 > 1 ? $0 / 100 : $0 }

        let values: [CirculationMeasure: CirculationValue] = [
            .maxPulse: whole(peak, "slag/min"),
            .pulseMinutes: CirculationValue(
                status: minutes.map { "\(Int($0.rounded())) av \(Int(PulseZones.goal)) min" } ?? "—",
                measured: minutes != nil, done: (minutes ?? 0) >= PulseZones.goal),
            .hrv: whole(latest("hrv"), "ms"),
            .restingPulse: whole(resting, "slag/min"),
            .breathing: CirculationValue(status: breathing.map { "\(HeartHologram.number($0)) andetag/min" } ?? "—",
                                         measured: breathing != nil),
            .vo2Max: CirculationValue(status: vo2Max.map { "\(HeartHologram.number($0)) ml/kg/min" } ?? "—",
                                      measured: vo2Max != nil),
            .oxygen: CirculationValue(status: oxygen.map { "\(Int(($0 * 100).rounded())) %" } ?? "—",
                                      measured: oxygen != nil),
        ]
        let vitals = CirculationVitals(pulseShare: minutes.map { $0 / PulseZones.goal }, restingPulse: resting,
                                       breathing: breathing, oxygen: oxygen)
        return (values, vitals, peak)
    }

    /// What a value in the circulation is and what to make of it, under the hologram when its label is chosen.
    private func circulationText(_ measure: CirculationMeasure, peak: Double?) -> String {
        switch measure {
        case .maxPulse:
            let ceiling = PulseZones(age: age).maximum
            let reached = peak.map { " Idag nådde du \(Int(($0 / ceiling * 100).rounded())) % av den." } ?? ""
            return "Dagens högsta puls, taket. Den högsta puls hjärtat klarar är ungefär 220 minus åldern, för dig cirka \(Int(ceiling)) slag/min.\(reached)"
        case .pulseMinutes:
            return "Minuter med puls över \(Int(PulseZones.threshold)). De tränar hjärtat att pumpa mer blod per slag. Sikta på minst \(Int(PulseZones.goal)) minuter om dagen. Ju fler minuter, desto mer lyser hjärtat."
        case .hrv:
            return "Variationen i tid mellan hjärtslagen, som sätts i sinusknutan. Högre än ditt normala tyder på att kroppens broms, det parasympatiska nervsystemet, är aktiv och att du är återhämtad."
        case .restingPulse:
            return "Golvet: vilopulsen på dagen, den lugnaste halvtimmen medan du är vaken. Ett vältränat hjärta pumpar mer blod per slag och klarar sig med färre slag. Hjärtat i bilden slår i din dagspuls."
        case .breathing:
            return "Andningsfrekvens, andetag per minut i vila, i snitt de senaste sju dagarna. Vuxna andas oftast 12–20 gånger i minuten. Lungorna i bilden andas i din takt."
        case .vo2Max:
            return "Hur mycket syre kroppen kan ta upp och använda vid högsta ansträngning. Ett av de starkaste måtten på hälsa, och det går att höja med träning."
        case .oxygen:
            return "Syremättnad: hur stor del av blodets hemoglobin som bär syre. Normalt 95–100 %. Lungorna i bilden fylls till din nivå."
        }
    }

    /// A chosen value under the hologram, and the way to its page.
    private func measureDetail(_ measure: CirculationMeasure, value: CirculationValue?) -> some View {
        let color = HologramPalette.color(measure.organ.rgb)
        return HStack(spacing: 12) {
            Image(systemName: measure.organ == .heart ? "heart.fill" : "lungs.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(measure.title)
                    .font(.subheadline.weight(.semibold))
                Text(value?.measured == true ? value!.status : "Ingen mätning ännu")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(10)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .contentShape(Rectangle())
    }

    /// Where a value in the circulation leads: the pulse minutes and HRV to their goals' pages, the others to their
    /// history.
    @ViewBuilder
    private func measureLink<Label: View>(_ measure: CirculationMeasure, @ViewBuilder label: () -> Label) -> some View {
        switch measure {
        case .pulseMinutes: link(.pulse, label: label)
        case .hrv: link(.hrv, label: label)
        case .restingPulse:
            NavigationLink {
                RestingPulseView(health: health)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                label()
            }
            .buttonStyle(.plain)
        default:
            let key = switch measure {
            case .maxPulse: "heart-rate"
            case .breathing: "respiratory-rate"
            case .vo2Max: "vo2-max"
            default: "oxygen"
            }
            if let reading = health.readings.first(where: { $0.id == key }) {
                NavigationLink {
                    history(reading)
                        .toolbar(.visible, for: .navigationBar)
                } label: {
                    label()
                }
                .buttonStyle(.plain)
            } else {
                label()
            }
        }
    }

    /// The day's goals as one gauge, as Aktivitetsindex draws its parts: each goal's colour for its share, up to a
    /// fifth each.
    private func dayGauge(_ goals: [DailyGoal], shares: [DailyGoal: Double]) -> some View {
        let parts = goals.map { goal in (goal.color, min(shares[goal] ?? 0, 1) * 100 / Double(goals.count)) }
        let total = parts.reduce(0) { $0 + $1.1 }
        return RisingGauge(arcs: parts.map { .init(color: $0.0, value: $0.1) }, lineWidth: 6) { value in
            Text("\(Int(value.rounded()))")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: 62, height: 62)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int(total.rounded())) procent av dagens mål")
    }

    /// First on Återhämtning: the brain with what the watch has measured of sleep and body, and in its corner this
    /// morning's recovery as a gauge.
    private func recoveryHero(_ log: BalanceLog) -> some View {
        let values = health.keep("recovery picture") { recoveryValues(log) }
        return VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                RadialGradient(colors: [GroundingPalette.accent.opacity(0.10), GroundingPalette.accent.opacity(0)],
                               center: .center, startRadius: 0, endRadius: 200)
                RecoveryHologram(values: values, selected: $recoveryPart)
                recoveryGauge(log)
                    .padding(.trailing, 4)
            }
            .frame(height: 300)
            .padding(.horizontal, -6)
            .padding(.vertical, -6)
            if let part = recoveryPart {
                VStack(alignment: .leading, spacing: 8) {
                    Text(part.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    recoveryLink(part) { recoveryDetail(part, value: values[part]) }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                Text("Sömn: snitt i år · Kropp: snitt 7 dagar · BDNF: idag")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: recoveryPart)
        .goalPanel()
    }

    /// The year's sleep, the last seven days of the body and today's HPₘ for BDNF, for the hologram.
    private func recoveryValues(_ log: BalanceLog) -> [RecoveryMeasure: RecoveryValue] {
        func days(_ key: KeyPath<BalanceDay, Double?>) -> [Date: Double] {
            Dictionary(log.days.compactMap { day in day[keyPath: key].map { (day.date, $0) } }, uniquingKeysWith: { first, _ in first })
        }
        var values = RecoveryValues.sleep(health.sleepNights, now: .now, calendar: calendar)
        values[.hrv] = RecoveryValues.body(.hrv, days(\.hrv), now: .now, calendar: calendar)
        values[.restingPulse] = RecoveryValues.body(.restingPulse, days(\.nightPulse), now: .now, calendar: calendar)
        values[.bdnf] = RecoveryValues.bdnf(pulseMinutes: today(.pulse))
        values[.calm] = RecoveryValues.calm(health.calmHoursByDay(), now: .now, calendar: calendar)
        return values
    }

    /// A chosen value under the hologram, with what it is judged against, and the way to its page.
    private func recoveryDetail(_ measure: RecoveryMeasure, value: RecoveryValue?) -> some View {
        let color = RecoveryRenderer.color(value?.state)
        let symbol = switch measure {
        case .deep, .sleep, .rem: "moon.fill"
        case .bdnf: "arrow.up.right"
        case .restingPulse, .calm: "heart.fill"
        case .hrv: "waveform.path.ecg"
        }
        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(measure.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(GoalStyle.ink)
                if let value {
                    Text("\(measure.format(value.value)) · \(measure.basis(value))")
                    Text(measure.goal(value))
                    if let week = value.week {
                        Text("Senaste 7 dagarna: \(measure.format(week))")
                    }
                } else {
                    Text("Ingen mätning ännu")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(10)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Where a value in the brain leads: sleep to the nights, HRV and LPₘ to their pages, BDNF to HPₘ and the pulse to its
    /// history.
    @ViewBuilder
    private func recoveryLink<Label: View>(_ measure: RecoveryMeasure, @ViewBuilder label: () -> Label) -> some View {
        switch measure {
        case .deep, .sleep, .rem: link(.sleep, label: label)
        case .hrv: link(.hrv, label: label)
        case .calm: link(.calm, label: label)
        case .restingPulse: measureLink(.restingPulse, label: label)
        case .bdnf: link(.pulse, label: label)
        }
    }

    /// This morning's recovery as a small gauge, coloured from low to high as the large one: a tap opens HRV, resting
    /// pulse and sleep behind it.
    private func recoveryGauge(_ log: BalanceLog) -> some View {
        let score = log.today.flatMap(log.recovery)
        return NavigationLink {
            recoveryPage(log)
                .toolbar(.visible, for: .navigationBar)
        } label: {
            RisingGauge(arcs: [.init(color: BalancePalette.recovery, value: score?.total ?? 0)],
                        gradient: BalancePalette.recoveryGradient, lineWidth: 6) { value in
                Text(score == nil ? "–" : "\(Int(value.rounded()))")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 62, height: 62)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.map { "Återhämtning idag, \(Int($0.total.rounded())) av 100" }
                            ?? "Återhämtning idag, ingen mätning")
        .accessibilityHint("Visar HRV, låg puls och sömn")
        .accessibilityAddTraits(.isButton)
    }

    /// Behind the recovery gauge: the index with what it is made of and what to make of it today.
    private func recoveryPage(_ log: BalanceLog) -> some View {
        ScrollView {
            recoveryTodayPanel(log)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle("Återhämtning idag")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsRecoveryAbout) { BalanceAboutView() }
    }

    /// The latest night, HRV and LPₘ, each the way to its own page. Values alone: recovery has no goals for the day.
    private func latestPanel(_ log: BalanceLog) -> some View {
        let night = health.sleepNights.max { $0.wakeDay < $1.wakeDay }
        let hrv = log.latest(\.hrv)
        let calm = today(.calm)
        return HStack(spacing: 8) {
            link(.sleep) {
                latestTile(.sleep, night.map { SleepNights.duration($0.asleep) },
                           night.map { calendar.isDateInToday($0.wakeDay) ? "i natt" : Self.shortDate($0.wakeDay) })
            }
            link(.hrv) { latestTile(.hrv, hrv.map { "\(Int($0.value.rounded())) ms" }, hrv.map { $0.isYesterday ? "igår" : "idag" }) }
            link(.calm) { latestTile(.calm, calm.map { "\(Int($0.rounded())) min" }, calm.map { _ in "idag" }) }
        }
    }

    private func latestTile(_ goal: DailyGoal, _ value: String?, _ when: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: goal.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(goal.color)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(height: 16)
            Text(value ?? "—")
                .font(.headline)
                .foregroundStyle(GoalStyle.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text([goal.title, when].compactMap { $0 }.joined(separator: " "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(GoalStyle.hairline) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(goal.spoken): \(value ?? "ingen mätning")\(when.map { ", \($0)" } ?? "")")
        .accessibilityAddTraits(.isButton)
    }

    /// Today's goals for physical activity as columns.
    private func goalsPanel(_ goals: [DailyGoal]) -> some View {
        let values = goals.map(today)
        let targets = goals.map(target)
        let sum = RecoveryGoalSum(zip(values, targets).map { value, target in value.map { $0 / target } ?? 0 })

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Dagens mål")
                Spacer()
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Self.swedish)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text(sum.share.map { "\(sum.reached < sum.measured ? min(99, Int(($0 * 100).rounded())) : Int(($0 * 100).rounded())) %" } ?? "—")
                    .font(.system(size: 40, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(sum.reached) av \(sum.measured)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text("mål nådda")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            // One column per goal; on large text they wrap into two rows.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top),
                                     count: typeSize.isAccessibilitySize ? 3 : goals.count),
                      alignment: .center, spacing: 16) {
                ForEach(Array(goals.enumerated()), id: \.element) { index, goal in
                    link(goal) {
                        GoalColumn(goal: goal, value: values[index], target: targets[index], grown: grown)
                    }
                }
            }

            positionLegend
        }
        .goalPanel()
    }

    /// What the tick on a column means, said once, with the tick itself.
    private var positionLegend: some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(GoalStyle.ink)
                .frame(width: 12, height: 2)
            Text("Där du är nu")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }

    // MARK: Fysisk aktivitet

    /// A whole calendar month as a heatmap of the days' activity index, this month first; the arrows or a swipe go
    /// back to earlier months with data.
    private func calendarPanel(_ log: BalanceLog) -> some View {
        let today = log.today?.date ?? calendar.startOfDay(for: .now)
        let current = monthStart(today)
        let earliest = log.days.first { ActivityScore($0) != nil }.map { monthStart($0.date) } ?? current
        let month = min(max(calendarMonth.map(monthStart) ?? current, earliest), current)
        let byDate = Dictionary(log.days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        let days = BalanceLog.monthDays(of: month, calendar: calendar).map { date in
            ScoreCalendar.Day(date: date, index: byDate[date].flatMap(ActivityScore.init)?.total, isFuture: date > today)
        }
        let scored = days.compactMap(\.index)
        let average = scored.isEmpty ? nil : scored.reduce(0, +) / Double(scored.count)
        let green = scored.filter { $0 >= ActivityScore.green }.count
        let title = month.formatted(.dateTime.month(.wide).year().locale(Self.swedish))

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Aktivitetskalender")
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
                monthButton("chevron.left", label: "Föregående månad", enabled: month > earliest) {
                    showMonth(month, step: -1)
                }
                Spacer(minLength: 8)
                VStack(spacing: 1) {
                    Text(title.prefix(1).uppercased() + title.dropFirst())
                        .font(.headline)
                        .contentTransition(.opacity)
                    Text(average.map { "Snitt \(Int($0.rounded())) · \(green) av \(scored.count) dagar i grönt" }
                         ?? "Ingen aktivitet registrerad")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                monthButton("chevron.right", label: "Nästa månad", enabled: month < current) {
                    showMonth(month, step: 1)
                }
            }
            ScoreCalendar(days: days, today: today, measure: "aktivitetsindex", selection: $calendarSelection)
                .ownsSwipes(swipeZones, as: "calendar")
                .id(month)
                .transition(.asymmetric(insertion: .move(edge: calendarForward ? .trailing : .leading)
                                                     .combined(with: .opacity),
                                        removal: .opacity))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24).onEnded { drag in
                        guard abs(drag.translation.width) > max(50, abs(drag.translation.height) * 1.5) else { return }
                        let step = drag.translation.width < 0 ? 1 : -1
                        if (step < 0 && month > earliest) || (step > 0 && month < current) { showMonth(month, step: step) }
                    }
                )
            if let selected = calendarSelection, let day = byDate[selected], monthStart(selected) == month {
                dayDetail(day)
                    .id(Self.dayDetailID)
                    .transition(.opacity)
            }
        }
        .clipped()
        .goalPanel()
    }

    private func monthButton(_ symbol: String, label: String, enabled: Bool,
                             action: @escaping () -> Void) -> some View {
        StepButton(symbol: symbol, label: label, enabled: enabled, action: action)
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

    /// The whole year below the month: a tap on a month in the wheel also turns the calendar to it. Under the wheel how
    /// far each goal was reached on average, for the year or the chosen month.
    private func yearPanel(_ log: BalanceLog) -> some View {
        let current = calendar.component(.year, from: log.today?.date ?? .now)
        // Last year too, once the log holds a couple of months of it: in January this year has only begun.
        let years = health.keep("years \(age ?? 0)") {
            [log.year(current - 1, calendar: calendar), log.year(current, calendar: calendar)]
                .filter { $0.year == current || ($0.index?.days ?? 0) >= 60 }
        }
        let year = years.first { $0.year == shownYear } ?? years[years.count - 1]
        let index = yearMonth.flatMap { number in year.months.first { $0.number == number }?.index } ?? year.index
        let choice = Binding<Int?>(get: { yearMonth }, set: { chooseMonth($0, in: year) })

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Aktivitetsår")
                Spacer()
                HStack(spacing: 4) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 0.5))
                        path.addLine(to: CGPoint(x: 14, y: 0.5))
                    }
                    .stroke(GoalStyle.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                    .frame(width: 14, height: 1)
                    Text("\(Int(ActivityScore.green))")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            ZStack(alignment: .top) {
                YearWheel(year: year.year, months: year.months.map { month in
                    YearWheel.Month(number: month.number, start: month.start, total: month.index?.total, green: month.green,
                                    slices: DailyGoal.physical.compactMap { goal in
                                        goal.part.map { (month.index?.points[$0] ?? 0, goal.color) }
                                    })
                }, total: year.index?.total, green: year.green, unit: "dagar", limit: ActivityScore.green, selection: choice)
                    .id(year.year)
                if years.count > 1 {
                    HStack {
                        monthButton("chevron.left", label: "Föregående år", enabled: year.year > years[0].year) { showYear(year.year - 1) }
                        Spacer()
                        monthButton("chevron.right", label: "Nästa år", enabled: year.year < current) { showYear(year.year + 1) }
                    }
                }
            }
            .frame(maxWidth: 360)
            .frame(maxWidth: .infinity)
            HStack(alignment: .top, spacing: 6) {
                ForEach(DailyGoal.physical) { goal in
                    let share = goal.part.flatMap { index?.points[$0] }.map { $0 * Double(DailyGoal.physical.count) }
                    VStack(spacing: 2) {
                        Image(systemName: goal.symbol)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(goal.color)
                            .frame(height: 14)
                        Text(share.map { "\(Int($0.rounded())) %" } ?? "—")
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(goal.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(goal.spoken)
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

    private func chooseMonth(_ number: Int?, in year: ActivityYear) {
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

    private func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// A day in the calendar, below it when tapped: its index as a gauge that fills up, and a bar for each of the five
    /// goals it is made of.
    private func dayDetail(_ day: BalanceDay) -> some View {
        let title = day.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Self.swedish))
        return VStack(alignment: .leading, spacing: 12) {
            Text(title.prefix(1).uppercased() + title.dropFirst())
                .font(.subheadline.weight(.semibold))
            if let index = ActivityIndex([day]) {
                let band = IndexBand(index.total)
                HStack(alignment: .center, spacing: 16) {
                    RisingGauge(arcs: DailyGoal.physical.map { goal in
                        .init(color: goal.color, value: goal.part.flatMap { index.points[$0] } ?? 0)
                    }) { value in
                        gaugeCenter(value, title: band.activityTitle, color: BalancePalette.band(band))
                    }
                    .frame(width: 142, height: 142)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(DailyGoal.physical) { goal in
                            goalRow(goal, value: goal.part.flatMap { index.averages[$0] })
                        }
                    }
                }
                // Another day fills up from nothing again.
                .id(day.date)
            } else {
                Text("Ingen mätning")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }

    /// A goal on that day: what was done, how much of the goal it was and a bar that fills up to it.
    private func goalRow(_ goal: DailyGoal, value: Double?) -> some View {
        let share = (value ?? 0) / goal.target
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(goal.title)
                    .font(.caption.weight(.medium))
                    .accessibilityLabel(goal.spoken)
                Spacer(minLength: 4)
                Text(value.map { "\(goal.format($0)) \(goal.unit)" } ?? "—")
                    .font(.caption.weight(.semibold))
                if value != nil {
                    Text("\(Int((share * 100).rounded())) %")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            RisingBar(share: min(share, 1), color: goal.color)
        }
    }

    // MARK: Återhämtning

    /// Every day's recovery, oldest first: sleep, LPₘ and HRV, without inventing missing readings.
    private func recoveryResults(_ log: BalanceLog) -> [RecoveryResult] {
        health.keep("recovery shares \(age ?? 0)") {
            let hrvDays = DailyGoalPage.hrvDays(health)
            return log.days.compactMap { day in
                let target = day.hrv == nil ? nil : HRVGoal.target(before: day.date, hrvDays, calendar: calendar)
                return RecoveryResult(date: day.date, shares: [
                    day.sleepPoints.map { Double($0) / 100 }, day.calmHours.map { $0 / CalmPulse.goal },
                    zip2(day.hrv, target).map { $0 / $1 }
                ])
            }
        }
    }

    /// The month's days by how recovered they were; a tap on a day shows its sleep, LPₘ and HRV.
    private func recoveryMonthPanel(_ results: [RecoveryResult]) -> some View {
        let today = calendar.startOfDay(for: .now)
        let current = monthStart(today)
        let earliest = results.first.map { monthStart($0.date) } ?? current
        let month = min(max(recoveryMonth ?? current, earliest), current)
        let shown = results.filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }
        let byDate = Dictionary(shown.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        let days = BalanceLog.monthDays(of: month, calendar: calendar).map { date in
            ScoreCalendar.Day(date: date, index: byDate[date]?.score, isFuture: date > today)
        }
        let name = month.formatted(.dateTime.month(.wide).year().locale(Self.swedish))
        return VStack(alignment: .leading, spacing: 14) {
            sectionLabel("Månadens återhämtning")
            HStack {
                monthButton("chevron.left", label: "Föregående månad", enabled: month > earliest) { showRecoveryMonth(month, step: -1) }
                Spacer()
                Text(name.prefix(1).uppercased() + name.dropFirst())
                    .font(.headline)
                Spacer()
                monthButton("chevron.right", label: "Nästa månad", enabled: month < current) { showRecoveryMonth(month, step: 1) }
            }
            recoverySummary(shown)
            ScoreCalendar(days: days, today: today, measure: "återhämtning", selection: $recoveryDay)
            HStack {
                Text("Lägre")
                Spacer()
                Text("Högre")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if let date = recoveryDay, let day = byDate[date] {
                Text(date.formatted(.dateTime.day().month(.wide).locale(Self.swedish)))
                    .font(.subheadline.weight(.semibold))
                recoveryGoalRows(day)
            }
        }
        .goalPanel()
    }

    private func showRecoveryMonth(_ month: Date, step: Int) {
        let next = calendar.date(byAdding: .month, value: step, to: month) ?? month
        recoveryMonth = next
        recoveryDay = nil
        // A month chosen in the year follows.
        if recoveryYearMonth != nil {
            recoveryYearMonth = calendar.component(.month, from: next)
            recoveryYear = calendar.component(.year, from: next)
        }
    }

    private func recoverySummary(_ days: [RecoveryResult]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(RecoveryResult.mean(days).map { "\(Int($0.total.rounded())) %" } ?? "—")
                .font(.system(size: 40, weight: .semibold))
                .monospacedDigit()
            Text(days.isEmpty ? "Ingen mätning" : "Snitt av sömn, LPₘ och HRV · \(days.count) \(days.count == 1 ? "dag" : "dagar")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func recoveryGoalRows(_ day: RecoveryResult) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(DailyGoal.recovery.enumerated()), id: \.element) { position, goal in
                HStack {
                    Label(goal.title, systemImage: goal.symbol)
                        .foregroundStyle(goal.color)
                    Spacer()
                    Text(RecoveryResult.average(position, [day]).map { "\(Int(($0 * 100).rounded())) %" } ?? "—")
                        .monospacedDigit()
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The year as a wheel of months, as on Fysisk aktivitet: a tap on a month turns the calendar to it. Under the wheel
    /// each part's average, for the year or the chosen month.
    private func recoveryYearPanel(_ results: [RecoveryResult]) -> some View {
        let current = calendar.component(.year, from: .now)
        let earliest = results.first.map { calendar.component(.year, from: $0.date) } ?? current
        let year = min(max(recoveryYear ?? current, earliest), current)
        let shown = results.filter { calendar.component(.year, from: $0.date) == year }
        let byMonth = Dictionary(grouping: shown) { calendar.component(.month, from: $0.date) }
        func green(_ days: [RecoveryResult]) -> Int { days.filter { $0.score >= ActivityScore.green }.count }
        let months = (1...12).map { number -> YearWheel.Month in
            let days = byMonth[number] ?? []
            let mean = RecoveryResult.mean(days)
            return YearWheel.Month(number: number, start: calendar.date(from: DateComponents(year: year, month: number)) ?? .now,
                                   total: mean?.total, green: green(days),
                                   slices: Array(zip(mean?.points ?? [], DailyGoal.recovery.map(\.color))))
        }
        let displayed = recoveryYearMonth.map { byMonth[$0] ?? [] } ?? shown
        let choice = Binding<Int?>(get: { recoveryYearMonth }, set: { number in
            recoveryYearMonth = number
            if let month = months.first(where: { $0.number == number }) {
                recoveryMonth = month.start
                recoveryDay = nil
            }
        })
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Årets återhämtning")
                Spacer()
                HStack(spacing: 4) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 0.5))
                        path.addLine(to: CGPoint(x: 14, y: 0.5))
                    }
                    .stroke(GoalStyle.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                    .frame(width: 14, height: 1)
                    Text("\(Int(ActivityScore.green))")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Gräns för grönt: \(Int(ActivityScore.green)) av 100")
            }
            ZStack(alignment: .top) {
                YearWheel(year: year, months: months, total: RecoveryResult.mean(shown)?.total, green: green(shown),
                          unit: "dagar", limit: ActivityScore.green, selection: choice)
                    .id(year)
                if earliest < current {
                    HStack {
                        monthButton("chevron.left", label: "Föregående år", enabled: year > earliest) {
                            recoveryYear = year - 1
                            recoveryYearMonth = nil
                        }
                        Spacer()
                        monthButton("chevron.right", label: "Nästa år", enabled: year < current) {
                            recoveryYear = year + 1
                            recoveryYearMonth = nil
                        }
                    }
                }
            }
            .frame(maxWidth: 360)
            .frame(maxWidth: .infinity)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: typeSize.isAccessibilitySize ? 2 : 3),
                      spacing: 12) {
                ForEach(Array(DailyGoal.recovery.enumerated()), id: \.element) { position, goal in
                    VStack(spacing: 2) {
                        Image(systemName: goal.symbol)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(goal.color)
                            .frame(height: 14)
                        Text(RecoveryResult.average(position, displayed).map { "\(Int(($0 * 100).rounded())) %" } ?? "—")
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

    private func recoveryTodayPanel(_ log: BalanceLog) -> some View {
        let today = log.today
        let score = today.flatMap(log.recovery)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                sectionLabel("Idag")
                Spacer()
                aboutButton { showsRecoveryAbout = true }
            }
            if let today, let score {
                let band = IndexBand(score.total)
                HStack(alignment: .center, spacing: 16) {
                    RisingGauge(arcs: [.init(color: BalancePalette.recovery, value: score.total)],
                                gradient: BalancePalette.recoveryGradient) { value in
                        gaugeCenter(value, title: band.recoveryTitle, color: BalancePalette.band(band))
                    }
                    .frame(width: 142, height: 142)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(RecoveryScore.Part.allCases) { part in
                            signalRow(part, score: score, today: today, log: log)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                verdict(score, log: log)
            } else {
                Text("Återhämtningen visas när klockan har mätt HRV, puls eller sömn med stadier.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }

    private func signalRow(_ part: RecoveryScore.Part, score: RecoveryScore, today: BalanceDay,
                           log: BalanceLog) -> some View {
        let last = log.days.count - 1
        let color = BalancePalette.signal(part)
        let status = score.scores[part].map { BalancePalette.band(IndexBand($0)) } ?? .secondary
        let value: String, detail: String
        switch part {
        case .hrv:
            let hrv = log.latest(\.hrv)
            let normal = log.normal(\.hrv, before: last)
            value = hrv.map { "\(Int($0.value.rounded())) ms" } ?? "—"
            detail = zip2(hrv, normal).map { hrv, normal in
                let change = Int(((hrv.value / normal - 1) * 100).rounded())
                return "\(hrv.isYesterday ? "igår · " : "")\(change >= 0 ? "+" : "−")\(abs(change)) % mot normalt"
            } ?? "ingen mätning"
        case .restingHeartRate:
            value = today.calmHours.map { DailyGoalPage.calm.quantity($0 * 60) } ?? "—"
            detail = today.calmHours == nil ? "ingen mätning" : "puls 40–70 · mål \(DailyGoalPage.calm.quantity(CalmPulse.goalMinutes))"
        case .sleep:
            value = today.sleep.map { SleepNights.duration($0 * 3600) } ?? "—"
            detail = today.sleepPoints.map { "\($0) av 100 poäng" }
                ?? (today.sleep == nil ? "ingen natt" : "sömnstadier saknas")
        }
        return HStack(spacing: 8) {
            Image(systemName: part == .hrv ? "waveform.path.ecg" : part == .restingHeartRate ? "heart.fill" : "moon.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(part.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(detail)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(status)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private func verdict(_ score: RecoveryScore, log: BalanceLog) -> some View {
        let text: String, symbol: String
        switch score.weakest {
        case .hrv? where log.latest(\.hrv)?.isYesterday == true:
            (text, symbol) = ("Gårdagens HRV var lägre än ditt normala och drar ner återhämtningen. Dagens är inte mätt än.",
                              "waveform.path.ecg")
        case .hrv?:
            (text, symbol) = ("HRV är lägre än ditt normala och drar ner återhämtningen idag.", "waveform.path.ecg")
        case .restingHeartRate?:
            (text, symbol) = ("Dagens tid med puls 40–70 slag/min är ännu under målet på 720 minuter.", "heart")
        case .sleep?:
            (text, symbol) = ("Sömnen drar ner indexet idag. Se sömnens tre målfaktorer.", "moon.zzz")
        case nil:
            (text, symbol) = score.total >= 80
                ? (score.scores.count == RecoveryScore.Part.allCases.count
                   ? "Alla signaler ser bra ut. Kroppen är redo för en aktiv dag."
                   : "Det som är mätt ser bra ut. Kroppen verkar redo för en aktiv dag.", "sparkles")
                : ("Signalerna ligger nära din normala nivå.", "equal.circle")
        }
        let color = BalancePalette.band(IndexBand(score.total))
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 18)
            Text(text)
                .font(.footnote)
                .foregroundStyle(GoalStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func balancePanel(_ log: BalanceLog) -> some View {
        let window = log.window(period)
        let points = window.map { day in
            BalanceTimeline.Point(date: day.date, activity: ActivityScore(day)?.total, recovery: log.recovery(day)?.total)
        }
        let selected = timelineSelection.flatMap { date in points.first { $0.date == date } }
        let activity = selected.map(\.activity) ?? log.activityIndex(window)?.total
        let recovery = selected.map(\.recovery) ?? log.recoveryIndex(window)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Aktivitet och återhämtning")
                Spacer()
                Text(selected.map { Self.shortDate($0.date) } ?? "snitt")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 20) {
                indexFigure("Aktivitet", activity, color: BalancePalette.activity)
                indexFigure("Återhämtning", recovery, color: BalancePalette.recovery)
                Spacer(minLength: 0)
                if let activity, let recovery {
                    zoneBadge(BalanceZone(activity: activity, recovery: recovery))
                }
            }
            BalanceTimeline(points: points, today: log.today?.date ?? .now, selection: $timelineSelection)
                .id(period)
            HStack(spacing: 12) {
                legendSwatch(BalancePalette.activity, "Aktivitet")
                HStack(spacing: 4) {
                    Capsule().fill(BalancePalette.recovery).frame(width: 14, height: 2.5)
                    Text("Återhämtning")
                }
                HStack(spacing: 4) {
                    Rectangle().fill(GoalStyle.ink.opacity(0.35)).frame(width: 12, height: 1)
                    Text("60")
                }
                Spacer(minLength: 0)
                Text("Dra för att läsa")
                    .foregroundStyle(.tertiary)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if let activity, let recovery {
                let zone = BalanceZone(activity: activity, recovery: recovery)
                Text(zone.advice)
                    .font(.footnote)
                    .foregroundStyle(GoalStyle.ink)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BalanceMap.color(zone).opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
        .goalPanel()
    }

    private func mapPanel(_ log: BalanceLog) -> some View {
        let window = log.window(period).filter { $0.date != log.today?.date }
        let points = window.compactMap { day -> BalanceMap.Point? in
            guard let activity = ActivityScore(day)?.total, let recovery = log.recovery(day)?.total else { return nil }
            return BalanceMap.Point(date: day.date, activity: activity, recovery: recovery)
        }
        let newest = points.last.map { calendar.isDateInYesterday($0.date) ? "Igår" : Self.shortDate($0.date) } ?? ""
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Balanskarta")
                Spacer()
                Text("\(points.count) hela dagar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if points.count >= 2 {
                BalanceMap(points: points, newestLabel: newest)
                    .id(period)
                HStack {
                    Label("Aktivitet", systemImage: "arrow.right")
                    Spacer()
                    Label("Återhämtning", systemImage: "arrow.up")
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                Text("Varje punkt är en hel dag. Den prickade linjen följer de senaste sju dagarna fram till den markerade.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Kartan visas när det finns minst två dagar med både aktivitet och återhämtning.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }

    private func signalsPanel(_ log: BalanceLog) -> some View {
        let window = log.window(period)
        let start = window.first?.date ?? .now
        let end = calendar.date(byAdding: .day, value: 1, to: window.last?.date ?? .now) ?? .now
        return VStack(alignment: .leading, spacing: 14) {
            sectionLabel("Kroppens signaler")
            signalBlock("HRV", unit: "ms", key: \.hrv, color: BalancePalette.recovery, higherIsBetter: true,
                        window: window, log: log, domain: start...end)
            Divider()
            signalBlock(RestingPulse.night.title, unit: "slag/min", key: \.nightPulse, color: BalancePalette.pulse(.night),
                        higherIsBetter: false, window: window, log: log, domain: start...end)
            Divider()
            signalBlock(RestingPulse.day.title, unit: "slag/min", key: \.dayPulse, color: BalancePalette.pulse(.day),
                        higherIsBetter: false, window: window, log: log, domain: start...end)
            NavigationLink {
                RestingPulseView(health: health)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                HStack {
                    Text("Mer om nattpuls och dagspuls")
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(GoalStyle.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text("Bandet är ditt normala: snittet ± en standardavvikelse de senaste 30 dagarna. Röda punkter ligger utanför åt det sämre hållet.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .goalPanel()
    }

    private func signalBlock(_ title: String, unit: String, key: KeyPath<BalanceDay, Double?>, color: Color,
                             higherIsBetter: Bool, window: [BalanceDay], log: BalanceLog,
                             domain: ClosedRange<Date>) -> some View {
        let points = window.compactMap { day in
            day[keyPath: key].map { SignalChart.Point(date: day.date.addingTimeInterval(43_200), value: $0) }
        }
        let usual = log.usualRange(key)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                if let latest = points.last {
                    Text("\(Int(latest.value.rounded())) \(unit)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(GoalStyle.ink.opacity(0.75))
                }
                Spacer()
                if let usual {
                    Text("normalt \(Int(usual.lowerBound.rounded()))–\(Int(usual.upperBound.rounded())) \(unit)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if points.isEmpty {
                Text("Ingen mätning under perioden.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                let trend = period == .month
                    ? zip(points, BalanceLog.centered(points.map(\.value))).compactMap { point, value in
                        value.map { SignalChart.Point(date: point.date, value: $0) }
                    }
                    : []
                SignalChart(points: points, usual: usual, color: color, higherIsBetter: higherIsBetter, domain: domain,
                            trend: trend)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Pieces

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func aboutButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Om indexen", systemImage: "info.circle")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(GoalStyle.ink)
    }

    private func gaugeCenter(_ value: Double, title: String, color: Color) -> some View {
        VStack(spacing: 0) {
            Text("\(Int(value.rounded()))")
                .font(.system(size: 38, weight: .semibold))
                .monospacedDigit()
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text("av 100")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
    }

    private func indexFigure(_ title: String, _ value: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(value.map { "\(Int($0.rounded()))" } ?? "—")
                .font(.system(size: 28, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .contentTransition(.numericText())
        }
    }

    private func zoneBadge(_ zone: BalanceZone) -> some View {
        let symbol = switch zone {
        case .ready: "arrow.up.forward"
        case .balanced: "checkmark"
        case .strained: "exclamationmark"
        case .recharge: "battery.25percent"
        }
        let color = BalanceMap.color(zone)
        return HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
            Text(zone.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(color.opacity(0.12), in: Capsule())
        .padding(.bottom, 4)
    }

    private func legendSwatch(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title)
        }
    }

    /// A tap opens the goal's page; Sömn opens the nights.
    @ViewBuilder
    private func link<Label: View>(_ goal: DailyGoal, @ViewBuilder label: () -> Label) -> some View {
        if goal == .sleep {
            NavigationLink {
                SleepDetailView(health: health, isBeta: isBeta)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                label()
            }
            .buttonStyle(.plain)
        } else if goal == .training {
            NavigationLink {
                TrainingDetailView(health: health, isBeta: isBeta)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                label()
            }
            .buttonStyle(.plain)
        } else if goal == .distance {
            NavigationLink {
                DistanceView(health: health, isBeta: isBeta)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                label()
            }
            .buttonStyle(.plain)
        } else if let page = goal.page {
            NavigationLink {
                DailyGoalDetailView(health: health, page: page, isBeta: isBeta, age: age)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                label()
            }
            .buttonStyle(.plain)
        } else if let key = goal.historyKey, let reading = health.readings.first(where: { $0.id == key }) {
            NavigationLink {
                history(reading)
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                label()
            }
            .buttonStyle(.plain)
        } else {
            label()
        }
    }

    private static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(swedish))
    }

    // MARK: Data

    /// The goal for today; HRV's is the person's own normal.
    private func target(_ goal: DailyGoal) -> Double {
        goal.page.map { $0.goal(health) } ?? goal.target
    }

    /// The last year from Apple Hälsa as the indexes and the calendar need it.
    private func makeLog() -> BalanceLog {
        func samples(_ key: String) -> [BalanceLog.Sample] {
            (health.metricHistory[key] ?? []).compactMap { entry in
                entry.numericValue.map { BalanceLog.Sample(date: entry.date, value: $0) }
            }
        }
        let nights: [BalanceLog.Night] = health.sleepNights.isEmpty
            ? (health.metricHistory["sleep"] ?? []).compactMap { entry in
                entry.numericValue.map { BalanceLog.Night(wakeDay: entry.date, hours: $0, sleepPoints: nil) }
            }
            : health.sleepNights.map { night in
                BalanceLog.Night(wakeDay: night.wakeDay, hours: night.asleep / 3600,
                                 sleepPoints: SleepScore.make(night)?.total)
            }
        let resting = health.restingPulse()
        return BalanceLog.make(
            now: .now, lookback: 366, calendar: calendar,
            steps: health.stepHistory.map { BalanceLog.Sample(date: $0.date, value: $0.count) },
            energy: samples("active-energy"), distance: samples("distance"),
            pulseMinutes: health.pulseMinutesByDay(age: age),
            calmHours: health.calmHoursByDay(),
            workouts: health.workouts.compactMap { workout in
                guard let start = workout.start, let minutes = workout.minutes else { return nil }
                return BalanceLog.Sample(date: start, value: minutes)
            },
            nights: nights, hrv: samples("hrv"), nightPulse: resting.night,
            dayPulse: resting.finishedDays(now: .now, calendar: calendar)
        )
    }

    /// The goal's value today, kept until the measurements change.
    private func today(_ goal: DailyGoal) -> Double? {
        health.keep("goal \(goal.rawValue) \(age ?? 0)") { value(goal, on: .now) }
    }

    /// The goal's value for a day: the day's total, training minutes from the workouts, the minutes with a high or a calm
    /// pulse, the day's HRV, or the night that ended that morning. nil where nothing was recorded.
    private func value(_ goal: DailyGoal, on day: Date) -> Double? {
        switch goal {
        case .sleep:
            return health.sleepNights.first { calendar.isDate($0.wakeDay, inSameDayAs: day) }
                .flatMap(SleepScore.make).map { Double($0.total) }
        case .calm:
            return health.calmHoursByDay()[calendar.startOfDay(for: day)].map { $0 * 60 }
        case .hrv:
            return DailyGoalPage.hrvDays(health)[calendar.startOfDay(for: day)]
        case .pulse:
            let start = calendar.startOfDay(for: day)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            let samples = health.pulse(from: start, to: end.addingTimeInterval(PulseZones.reach))
            let pulse = PulseMinutesLog.day(start, samples, zones: PulseZones(age: age), calendar: calendar)
            return pulse.samples.isEmpty ? nil : pulse.pulseMinutes
        case .training:
            let minutes = health.workouts
                .filter { $0.start.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
                .compactMap(\.minutes)
            return minutes.isEmpty ? (calendar.isDateInToday(day) ? 0 : nil) : minutes.reduce(0, +)
        case .steps:
            return health.stepHistory.first { calendar.isDate($0.date, inSameDayAs: day) }?.count
        default:
            guard let key = goal.historyKey else { return nil }
            let values = (health.metricHistory[key] ?? [])
                .filter { calendar.isDate($0.date, inSameDayAs: day) }
                .compactMap(\.numericValue)
            return values.isEmpty ? nil : values.reduce(0, +)
        }
    }
}

/// Both values, or nil.
private func zip2<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}

/// How the activity and recovery indexes are made, in plain Swedish.
struct BalanceAboutView: View {
    @Environment(\.dismiss) private var dismiss

    private let items: [(String, String)] = [
        ("Aktivitetsindex", "Hur nära du kommer dagens fem mål för fysisk aktivitet, från 0 till 100: 10 000 steg, 500 kcal, 8 km, 10 minuter med puls över 130 (HPₘ) och 30 minuters träning. Varje mål ger upp till 20 poäng, som i Dagens mål. Ett mål utan mätning ger inga poäng. För en vecka eller månad är det snittet av hela dagar; dagen som pågår räknas inte."),
        ("Återhämtningsindex", "Index från 0 till 100. HRV ger 40 poäng mot ditt eget normala, LPₘ 25 utifrån dagens uppmätta minuter och nattens sömn 35. Om dagens HRV inte är mätt används gårdagens."),
        ("Hjärnbilden", "Sömn i snitt, REMavg och djupsömn är snitt för årets nätter. Grönt är minst 7 timmar, minst 1 timme och 30 minuter REM och minst 16 % djupsömn. HRV och nattpuls är snitt för de senaste sju dagarna mot ditt eget normala, de 30 dagarna före. Orange är HRV som är lägre, eller nattpuls som är högre, än din vanliga variation. BDNF mäts inte: pilen stiger när dagens HPₘ är nått, för hög puls får kroppen att bilda mer BDNF. Skriver klockan ingen HRV till Apple Hälsa visas LPₘ i stället."),
        ("Ditt normala", "Snittet av upp till 30 dagar före. Finns färre än fyra mätningar används alla dagar som finns."),
        ("HRV", "Variationen i tid mellan hjärtslagen (SDNN). Högre än normalt tyder på god återhämtning; lägre kan komma av hård träning, stress, alkohol eller en begynnande infektion. 20 % över det normala ger full poäng."),
        ("Nattpuls", "Vilopuls på natten: snittpulsen medan du sover, för natten som slutade på morgonen. En tupplur räknas inte. Sen mat, alkohol, stress och infektioner syns ofta här."),
        ("Dagspuls", "Vilopuls på dagen: den lugnaste halvtimmen medan du är vaken. Den följer mest konditionen och hur mycket dagen krävde. Kräver tre timmars uppmätt puls."),
        ("LPₘ", "Low Pulse/minute: minuter per dag med låg, lugn puls, mellan 40 och 70 slag/min. 720 minuter, alltså 12 timmar, ger full poäng."),
        ("HPₘ", "High Pulse/minute: minuter per dag med hög puls, över 130 slag/min. Målet är minst 10 minuter."),
        ("Sömn", "Full poäng kräver minst 7 timmars sömn, minst 2 timmar REM och mindre än 30 minuter vaken tid. Tre lika viktade faktorer. Utan sömnstadier saknas sömnpoäng."),
        ("Månadens och årets återhämtning", "Snittet av tre värden, upp till 100 % var. Sömn: minst 7 timmar, minst 2 timmar REM och under 30 minuter vaken. LPₘ: 720 minuter med puls mellan 40 och 70. HRV: minst ditt normala, snittet de senaste 30 dagarna minus en halv standardavvikelse, efter fyra dagar med mätning. Ett värde utan mätning räknas inte med."),
        ("Balans", "Varje dag placeras efter aktivitet och återhämtning, delat vid 60: Redo för mer, I balans, Hög belastning och Ladda om."),
        ("Inte en medicinsk bedömning", "Indexen är en vägledning från klockans och telefonens mätningar, inte en diagnos. Kontakta vården om du mår dåligt.")
    ]

    var body: some View {
        NavigationStack {
            List(items, id: \.0) { title, text in
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(text).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
            .navigationTitle("Om indexen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klar") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Goals

private enum DailyGoal: String, CaseIterable, Identifiable {
    case steps, energy, distance, pulse, training, sleep, calm, hrv

    var id: Self { self }

    /// Fysisk aktivitet's goals, and what Återhämtning's month and year are made of.
    static let physical: [DailyGoal] = [.steps, .energy, .distance, .pulse, .training]
    static let recovery: [DailyGoal] = [.sleep, .calm, .hrv]

    var title: String {
        switch self {
        case .steps: "Steg"
        case .energy: "Energi"
        case .distance: "Distans"
        case .pulse: "HPₘ"
        case .training: "Träning"
        case .sleep: "Sömn"
        case .calm: "LPₘ"
        case .hrv: "HRV"
        }
    }

    var unit: String {
        switch self {
        case .steps: "steg"
        case .energy: "kcal"
        case .distance: "km"
        case .pulse: "min"
        case .training: "min"
        case .sleep: "poäng"
        case .calm: "min"
        case .hrv: "ms"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .energy: "flame"
        case .distance: "point.topleft.down.to.point.bottomright.curvepath"
        case .pulse: "heart.fill"
        case .training: "stopwatch"
        case .sleep: "moon"
        case .calm: "heart.circle"
        case .hrv: "waveform.path.ecg"
        }
    }

    /// Everyday goals, until the patient can set their own.
    var target: Double {
        if let part { return part.goal }
        return switch self {
        case .sleep: 100
        case .calm: CalmPulse.goalMinutes
        case .hrv: 50
        default: 1
        }
    }

    /// Its part of the activity index, for the five goals for physical activity.
    var part: ActivityScore.Part? { ActivityScore.Part(rawValue: rawValue) }

    /// One clear colour per goal, at the top of its column.
    var color: Color {
        switch self {
        case .steps: BalancePalette.steps
        case .energy: BalancePalette.energy
        case .distance: BalancePalette.distance
        case .pulse: DailyGoalPage.pulse.main
        case .training: BalancePalette.training
        case .sleep: BalancePalette.sleep
        case .calm: DailyGoalPage.calm.main
        case .hrv: DailyGoalPage.hrv.main
        }
    }

    /// The lighter shade its column fades to at the bottom.
    var light: Color {
        switch self {
        case .training: BalancePalette.trainingLight
        case .sleep: BalancePalette.sleepLight
        default: page?.light ?? color
        }
    }

    /// What VoiceOver says.
    var spoken: String {
        switch self {
        case .pulse: "Minuter med hög puls"
        case .calm: "Minuter med låg puls"
        default: title
        }
    }

    /// The page of its own a goal opens, where it has one.
    var page: DailyGoalPage? {
        switch self {
        case .steps: .steps
        case .energy: .energy
        case .distance: .distance
        case .pulse: .pulse
        case .calm: .calm
        case .hrv: .hrv
        default: nil
        }
    }

    /// The measurement behind the goal, for its history and daily values.
    var historyKey: String? {
        switch self {
        case .steps: "steps"
        case .energy: "active-energy"
        case .distance: "distance"
        case .pulse: nil
        case .sleep: "sleep"
        case .training, .calm, .hrv: nil
        }
    }

    func format(_ value: Double) -> String {
        switch self {
        case .distance: value.formatted(.number.precision(.fractionLength(1)).locale(.swedish))
        default: Int(value.rounded()).formatted(.number.locale(.swedish))
        }
    }
}

private struct GoalDay: Identifiable {
    let date: Date
    let value: Double?
    var id: Date { date }
}

/// The serious panel style Aktivitet and Kost share.
enum GoalStyle {
    static let page = Color(red: 0.955, green: 0.958, blue: 0.966)
    static let ink = Color(red: 0.12, green: 0.13, blue: 0.16)
    static let hairline = Color.black.opacity(0.08)
}

private extension Locale {
    static let swedish = Locale(identifier: "sv_SE")
}

/// A goal's column on Aktivitet, with the day's value against its target.
private struct GoalColumn: View {
    let goal: DailyGoal
    let value: Double?
    let target: Double
    let grown: CGFloat

    var body: some View {
        let progress = value.map { $0 / target } ?? 0
        GoalPillar(symbol: goal.symbol, title: goal.title, progress: value == nil ? nil : progress, color: goal.color, light: goal.light, grown: grown)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(goal.spoken): \(value.map { "\(goal.format($0)) av \(goal.format(target)) \(goal.unit)" } ?? "ingen mätning")")
    }
}

/// A goal as a column: the top is the goal and the fill is the day so far, capped by a tick that marks where you are.
/// The tick starts at the bottom in the morning and rises with the fill. Past the goal the column is full, the tick
/// sits on top and a small mark shows the goal is reached.
struct GoalPillar: View {
    let symbol: String
    let title: String
    /// 1 at the goal; nil without a measurement.
    let progress: Double?
    let color: Color
    /// The shade it fades to at the bottom.
    let light: Color
    /// 0 to 1 as it rises.
    let grown: CGFloat
    /// The value and the goal in words, under the title.
    var value: String? = nil
    var target: String? = nil

    private let height: CGFloat = 112
    private let width: CGFloat = 22

    var body: some View {
        let progress = progress ?? 0
        let fill = min(progress, 1) * grown
        VStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(color.opacity(0.12))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [color, light], startPoint: .top, endPoint: .bottom))
                    .frame(height: height * fill)
            }
            .frame(width: width, height: height)
            // Over the column, so the wider tick never widens the column itself.
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(GoalStyle.ink)
                    .frame(width: width + 8, height: 2)
                    .offset(y: -height * fill + 1)
            }
            .overlay(alignment: .top) {
                if progress >= 1 {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.top, 5)
                }
            }

            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(color)
                    .frame(height: 14)
                Text(self.progress == nil ? "—" : "\(progress < 1 ? min(99, Int((progress * 100).rounded())) : Int((progress * 100).rounded())) %")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let value {
                    Text(value)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.top, 4)
                }
                if let target {
                    Text(target)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

/// A round button that steps back or forward, between months, years and nights.
struct StepButton: View {
    let symbol: String
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? GoalStyle.ink : Color.secondary.opacity(0.4))
                .frame(width: 34, height: 34)
                .background(GoalStyle.page, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

extension View {
    /// A white panel with a hairline edge and modest corners; no shadow, no glow.
    func goalPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(GoalStyle.hairline) }
    }
}
