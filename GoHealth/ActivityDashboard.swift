import Charts
import SwiftUI

/**
 Aktivitet in two parts, each opening with a hologram. Fysisk aktivitet: the heart, lungs and great vessels with the
 day's pulse, HRV, breathing, VO₂ max and oxygen on them, and the day's goals as one gauge; then today's goals for steps, energy, distance, pulse minutes and
 training, and over a week or a month the activity index, the trend of each goal and a calendar of active days.
 Återhämtning: Grounding's brain, with this morning's recovery as a gauge that opens HRV, resting pulse and sleep; then
 today's goals for the autonomic nervous system (sleep, Grounding, calm pulse and HRV), activity against recovery day by
 day, the balance map and the body's signals against their usual range. A tap on a goal's column opens a page of its
 own with the streak and personal bests; Sömn opens the nights.
 */
struct ActivityDashboard<History: View>: View {
    enum Segment: String, CaseIterable {
        case physical = "Fysisk aktivitet"
        case recovery = "Återhämtning"

        var symbol: String { self == .physical ? "figure.run" : "bolt.heart" }
    }

    @ObservedObject var health: HealthStore
    var isBeta = false
    /// For the pulse zones and the highest pulse the heart manages; 40 when the profile has none.
    var age: Int? = nil
    var refresh: () async -> Void = {}
    @ViewBuilder var history: (HealthReading) -> History
    @ObservedObject private var grounding = GroundingStore.shared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isFrontTab) private var isFrontTab
    @SceneStorage("activitySegment") private var segment = Segment.physical
    @SceneStorage("activityPeriod") private var period = BalancePeriod.week
    /// The part whose lower panels are in place.
    @State private var settled: Segment?
    @State private var trendGoal = DailyGoal.steps
    @State private var trendSelection: Date?
    @State private var calendarSelection: Date?
    /// The month the activity calendar shows; nil for this month.
    @State private var calendarMonth: Date?
    @State private var calendarForward = false
    @State private var timelineSelection: Date?
    @State private var showsAbout = false
    /// "Om indexen" from the page behind the recovery gauge, which sits over the tab.
    @State private var showsRecoveryAbout = false
    /// 0 to 1 as today's columns rise when the page opens.
    @State private var grown: CGFloat = 0
    /// The part chosen in each hologram.
    @State private var circulationPart: CirculationMeasure?
    @State private var brainPart: BrainRegion?

    private let calendar = Calendar.current
    private static var swedish: Locale { Locale(identifier: "sv_SE") }

    var body: some View {
        let log = health.keep("log", makeLog)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                segmentPicker
                switch segment {
                case .physical:
                    circulationHero
                    goalsPanel(DailyGoal.physical)
                    if settled == segment {
                        periodPicker(log)
                        activityIndexPanel(log)
                        trendPanel(log)
                        calendarPanel(log)
                    }
                case .recovery:
                    brainHero(log)
                    goalsPanel(DailyGoal.recovery)
                    if settled == segment {
                        periodPicker(log)
                        balancePanel(log)
                        mapPanel(log)
                        signalsPanel(log)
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
            .padding(.top, 16)
            .padding(.bottom, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .refreshable { await refresh() }
        .onAppear {
            grounding.use(beta: isBeta)
            if isFrontTab { rise() }
        }
        // The tap answers first with what is in view; the panels further down follow at once.
        .task(id: segment) {
            guard settled != segment else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { settled = segment }
        }
        .onChange(of: isFrontTab) { _, isFront in if isFront { rise() } else if !reduceMotion { grown = 0 } }
        .onChange(of: period) {
            trendSelection = nil
            timelineSelection = nil
        }
        .sheet(isPresented: $showsAbout) { BalanceAboutView() }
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
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { segment = choice }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: choice.symbol)
                            .symbolVariant(selected ? .fill : .none)
                        Text(choice.rawValue)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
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

    /// First on Fysisk aktivitet: the heart, lungs and great vessels as a hologram, each goal lighting its part, and
    /// the whole day's goals as one gauge.
    private var circulationHero: some View {
        let goals = DailyGoal.physical
        var shares: [DailyGoal: Double] = [:]
        for goal in goals {
            if let value = today(goal) { shares[goal] = value / target(goal) }
        }
        let now = health.keep("circulation \(age ?? 0)", circulationNow)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                sectionLabel("Ditt kretslopp idag")
                Spacer()
                dayGauge(goals, shares: shares)
            }
            ZStack {
                RadialGradient(colors: [GroundingPalette.accent.opacity(0.10), GroundingPalette.accent.opacity(0)],
                               center: .center, startRadius: 0, endRadius: 230)
                HeartHologram(values: now.values, vitals: now.vitals, selected: $circulationPart)
            }
            .frame(height: 420)
            .padding(.horizontal, -6)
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
        let resting = health.restingHeartRateHistory.max { $0.date < $1.date }?.beatsPerMinute ?? latest("resting-heart-rate")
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
            return "Golvet: pulsen i vila. Ett vältränat hjärta pumpar mer blod per slag och klarar sig med färre slag. Hjärtat i bilden slår i din vilopuls."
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
        default:
            let key = switch measure {
            case .maxPulse: "heart-rate"
            case .restingPulse: "resting-heart-rate"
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

    /// First on Återhämtning: Grounding's brain, lit by today's chapter, with this morning's recovery as a gauge and
    /// the way to the chapter.
    private func brainHero(_ log: BalanceLog) -> some View {
        let listened = grounding.log
        let progress = min(listened.value(on: .now, calendar: calendar), 1)
        let chapter = GroundingChapter.next(listened, now: .now, calendar: calendar)
        let reach = listened.reach(chapter.id, on: .now, calendar: calendar)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                sectionLabel("Ditt nervsystem idag")
                Spacer()
                recoveryGauge(log)
            }
            ZStack {
                RadialGradient(colors: [GroundingPalette.accent.opacity(0.10), GroundingPalette.accent.opacity(0)],
                               center: .center, startRadius: 0, endRadius: 220)
                BrainHologram(progress: progress, selected: $brainPart)
            }
            .frame(height: 390)
            .padding(.horizontal, -6)
            if let part = brainPart {
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(BrainRenderer.color(part.rgb)).frame(width: 8, height: 8).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(part.title) · \(part.role)")
                            .font(.footnote.weight(.semibold))
                        Text(part.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .transition(.opacity)
            }
            GroundingBar(progress: progress)
            link(.grounding) {
                HStack(spacing: 10) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(GroundingPalette.accent, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(progress >= 1 ? "Dagens kapitel är klart"
                             : reach > 0 ? "Fortsätt med kapitel \(chapter.number)" : "Lyssna på kapitel \(chapter.number)")
                            .font(.subheadline.weight(.semibold))
                        Text(progress >= 1 ? "Nästa: \(chapter.title)"
                             : "\(chapter.title) · \(GroundingPanel.clock(reach)) av \(GroundingPanel.clock(chapter.duration))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
        }
        .animation(.easeInOut(duration: 0.25), value: brainPart)
        .goalPanel()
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
        .accessibilityHint("Visar HRV, vilopuls och sömn")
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

    /// Today's goals as columns: those for physical activity, or those for the autonomic nervous system.
    private func goalsPanel(_ goals: [DailyGoal]) -> some View {
        let values = goals.map(today)
        let targets = goals.map(target)
        let progress = zip(values, targets).map { value, target in value.map { $0 / target } }
        let reached = progress.filter { ($0 ?? 0) >= 1 }.count
        let overall = progress.map { min($0 ?? 0, 1) }.reduce(0, +) / Double(goals.count)

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Dagens mål")
                Spacer()
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Self.swedish)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text("\(Int((overall * 100).rounded())) %")
                    .font(.system(size: 40, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(reached) av \(goals.count)")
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

    private func activityIndexPanel(_ log: BalanceLog) -> some View {
        let index = log.activityIndex(log.window(period))
        let previous = log.activityIndex(log.window(period, back: 1))
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                sectionLabel("Aktivitetsindex")
                Spacer()
                aboutButton { showsAbout = true }
            }
            if let index {
                let band = IndexBand(index.total)
                HStack(alignment: .center, spacing: 16) {
                    RisingGauge(arcs: ActivityScore.Part.allCases.map {
                        .init(color: BalancePalette.part($0), value: index.points[$0] ?? 0)
                    }) { value in
                        gaugeCenter(value, title: band.activityTitle, color: BalancePalette.band(band))
                    }
                    .frame(width: 142, height: 142)
                    .id(period)
                    VStack(alignment: .leading, spacing: 11) {
                        ForEach(ActivityScore.Part.allCases) { part in
                            partRow(part, average: index.averages[part], share: index.shares[part])
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Aktivitetsindex \(Int(index.total.rounded())) av 100, \(band.activityTitle)")
                if let previous {
                    change(index.total - previous.total, against: period.previous)
                }
                Text("Snitt per hel dag. Steg och aktiv energi ger upp till 35 poäng var, träning 30.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Indexet visas när det finns steg, aktiv energi eller träning från Apple Hälsa.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }

    private func partRow(_ part: ActivityScore.Part, average: Double?, share: Double?) -> some View {
        let color = BalancePalette.part(part)
        let share = share ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(part.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(average.map { "\(Self.number($0)) \(part.unit)/dag" } ?? "—")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.12))
                    Capsule()
                        .fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: geometry.size.width * share)
                }
            }
            .frame(height: 6)
            Text("i snitt \(Int((share * 100).rounded())) % av dagsmålet")
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
        }
    }

    private func trendPanel(_ log: BalanceLog) -> some View {
        let goal = trendGoal
        let window = log.window(period)
        let values = window.map { goal.value(in: $0) }
        let bars = zip(window, values).map { TrendBars.Bar(date: $0.date, value: $1) }
        let met = values.filter { ($0 ?? 0) >= goal.target }.count
        let measured = values.compactMap { $0 }
        let average = measured.isEmpty ? nil : measured.reduce(0, +) / Double(measured.count)

        return VStack(alignment: .leading, spacing: 14) {
            sectionLabel("Trend")
            picker(goal)
            HStack(alignment: .lastTextBaseline) {
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text("\(met)/\(window.count)")
                        .font(.system(size: 30, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("dagar nådde målet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let average {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(goal.format(average))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Text("snitt \(goal.unit) per dag")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)

            TrendBars(bars: bars, target: goal.target, color: goal.color,
                      label: { "\(goal.format($0)) \(goal.unit)" }, goalLabel: "Mål \(goal.format(goal.target))",
                      average: period == .month ? BalanceLog.rolling(values) : [],
                      today: log.today?.date ?? .now, selection: $trendSelection)
                .id("\(period.rawValue)-\(goal.rawValue)")

            HStack(spacing: 12) {
                legendSwatch(goal.color, "Nådde målet")
                legendSwatch(goal.color.opacity(0.3), "Under målet")
                if period == .month {
                    HStack(spacing: 4) {
                        Capsule().fill(GoalStyle.ink.opacity(0.78)).frame(width: 14, height: 2.5)
                        Text("7 dagars snitt")
                    }
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .goalPanel()
    }

    /// A whole calendar month as a heatmap of the days' activity index, this month first; the arrows or a swipe go
    /// back to earlier months with data.
    private func calendarPanel(_ log: BalanceLog) -> some View {
        let today = log.today?.date ?? calendar.startOfDay(for: .now)
        let current = monthStart(today)
        let earliest = log.days.first { ActivityScore($0) != nil }.map { monthStart($0.date) } ?? current
        let month = min(max(calendarMonth.map(monthStart) ?? current, earliest), current)
        let byDate = Dictionary(log.days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        let days = BalanceLog.monthDays(of: month, calendar: calendar).map { date in
            ActivityCalendar.Day(date: date, index: byDate[date].flatMap(ActivityScore.init)?.total, isFuture: date > today)
        }
        let scored = days.compactMap(\.index)
        let average = scored.isEmpty ? nil : scored.reduce(0, +) / Double(scored.count)
        let green = scored.filter { $0 >= 70 }.count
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
            ActivityCalendar(days: days, today: today, selection: $calendarSelection)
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
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                Text("Varje ruta är en dag, färgad efter aktivitetsindex: grönt är högt och orange lågt. Tryck på en dag för att se vad den bestod av, och svep eller använd pilarna för att byta månad.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .clipped()
        .goalPanel()
    }

    private func monthButton(_ symbol: String, label: String, enabled: Bool,
                             action: @escaping () -> Void) -> some View {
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

    private func showMonth(_ month: Date, step: Int) {
        guard let next = calendar.date(byAdding: .month, value: step, to: month) else { return }
        calendarForward = step > 0
        withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85)) {
            calendarMonth = next
            calendarSelection = nil
        }
    }

    private func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    private func dayDetail(_ day: BalanceDay) -> some View {
        let score = ActivityScore(day)
        let items: [(String, String, Color)] = [
            ("figure.walk", day.steps.map { "\(Self.number($0)) steg" } ?? "—", BalancePalette.steps),
            ("flame", day.energy.map { "\(Self.number($0)) kcal" } ?? "—", BalancePalette.energy),
            ("stopwatch", day.training.map { "\(Self.number($0)) min" } ?? "—", BalancePalette.training),
            ("point.topleft.down.to.point.bottomright.curvepath",
             day.distance.map { "\($0.formatted(.number.precision(.fractionLength(1)).locale(Self.swedish))) km" } ?? "—",
             BalancePalette.distance)
        ]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                let title = day.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Self.swedish))
                Text(title.prefix(1).uppercased() + title.dropFirst())
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let score {
                    Text("Index \(Int(score.total.rounded()))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(BalancePalette.band(IndexBand(score.total)))
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(items, id: \.0) { symbol, text, color in
                    HStack(spacing: 6) {
                        Image(systemName: symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(color)
                            .frame(width: 16)
                        Text(text)
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Återhämtning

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
                verdict(score, sleep: today.sleep)
            } else {
                Text("Återhämtningen visas när klockan har mätt HRV, vilopuls eller sömn.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }

    private func signalRow(_ part: RecoveryScore.Part, score: RecoveryScore, today: BalanceDay,
                           log: BalanceLog) -> some View {
        let last = log.days.count - 1
        let yesterday = last > 0 ? log.days[last - 1] : nil
        let color = BalancePalette.signal(part)
        let status = score.scores[part].map { BalancePalette.band(IndexBand($0)) } ?? .secondary
        let value: String, detail: String
        switch part {
        case .hrv:
            let hrv = today.hrv ?? yesterday?.hrv
            let normal = log.normal(\.hrv, before: last)
            value = hrv.map { "\(Int($0.rounded())) ms" } ?? "—"
            detail = zip2(hrv, normal).map { hrv, normal in
                let change = Int(((hrv / normal - 1) * 100).rounded())
                return "\(change >= 0 ? "+" : "−")\(abs(change)) % mot normalt"
            } ?? "ingen mätning"
        case .restingHeartRate:
            let resting = today.restingHeartRate ?? yesterday?.restingHeartRate
            let normal = log.normal(\.restingHeartRate, before: last)
            value = resting.map { "\(Int($0.rounded())) slag/min" } ?? "—"
            detail = zip2(resting, normal).map { resting, normal in
                let change = Int((resting - normal).rounded())
                return change == 0 ? "som normalt" : "\(change > 0 ? "+" : "−")\(abs(change)) mot normalt"
            } ?? "ingen mätning"
        case .sleep:
            value = today.sleep.map { SleepNights.duration($0 * 3600) } ?? "—"
            detail = today.restorative.map { "djup + REM \(Int(($0 * 100).rounded())) %" }
                ?? (today.sleep == nil ? "ingen natt" : "av 8 timmar")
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

    private func verdict(_ score: RecoveryScore, sleep: Double?) -> some View {
        let text: String, symbol: String
        switch score.weakest {
        case .hrv?:
            (text, symbol) = ("HRV är lägre än ditt normala och drar ner återhämtningen idag.", "waveform.path.ecg")
        case .restingHeartRate?:
            (text, symbol) = ("Vilopulsen är högre än normalt och drar ner återhämtningen idag.", "heart")
        case .sleep?:
            (text, symbol) = ("Sömnen drar ner återhämtningen idag. Sikta på runt åtta timmar i natt.", "moon.zzz")
        case nil where (sleep ?? RecoveryScore.sleepNeed) < 7:
            (text, symbol) = ("HRV och vilopuls ser bra ut, men natten var kortare än sju timmar.", "moon.zzz")
        case nil:
            (text, symbol) = score.total >= 80
                ? ("Alla signaler ser bra ut. Kroppen är redo för en aktiv dag.", "sparkles")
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
            signalBlock("Vilopuls", unit: "slag/min", key: \.restingHeartRate, color: BalancePalette.restingHeartRate,
                        higherIsBetter: false, window: window, log: log, domain: start...end)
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

    private func change(_ difference: Double, against previous: String) -> some View {
        let points = Int(difference.rounded())
        let color = points > 0 ? KostPalette.good : points < 0 ? KostPalette.low : Color.secondary
        return HStack(spacing: 6) {
            Image(systemName: points > 0 ? "arrow.up.right" : points < 0 ? "arrow.down.right" : "arrow.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(color, in: Circle())
            Text(points == 0 ? "Samma som \(previous)" : "\(points > 0 ? "+" : "−")\(abs(points)) mot \(previous)")
                .font(.footnote.weight(.medium))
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

    /// A plain segmented control: the chosen goal on a white segment with a hairline, the others on grey.
    private func picker(_ selection: DailyGoal) -> some View {
        HStack(spacing: 0) {
            ForEach(DailyGoal.trendChoices) { goal in
                let selected = goal == selection
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        trendGoal = goal
                        trendSelection = nil
                    }
                } label: {
                    Text(goal.title)
                        .font(.footnote.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? GoalStyle.ink : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(.white)
                                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(GoalStyle.hairline) }
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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

    private static func number(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number.locale(swedish))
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
                entry.numericValue.map { BalanceLog.Night(wakeDay: entry.date, hours: $0, restorative: nil) }
            }
            : health.sleepNights.map { night in
                let asleep = night.asleep
                let restorative = night.hasStages && asleep > 0
                    ? (night.duration(.deep) + night.duration(.rem)) / asleep : nil
                return BalanceLog.Night(wakeDay: night.wakeDay, hours: asleep / 3600, restorative: restorative)
            }
        let resting = health.restingHeartRateHistory.isEmpty
            ? samples("resting-heart-rate")
            : health.restingHeartRateHistory.map { BalanceLog.Sample(date: $0.date, value: $0.beatsPerMinute) }
        return BalanceLog.make(
            now: .now, lookback: 366, calendar: calendar,
            steps: health.stepHistory.map { BalanceLog.Sample(date: $0.date, value: $0.count) },
            energy: samples("active-energy"), distance: samples("distance"),
            workouts: health.workouts.compactMap { workout in
                guard let start = workout.start, let minutes = workout.minutes else { return nil }
                return BalanceLog.Sample(date: start, value: minutes)
            },
            nights: nights, hrv: samples("hrv"), restingHeartRate: resting
        )
    }

    /// The goal's value today, kept until the measurements change; Grounding grows while a chapter plays.
    private func today(_ goal: DailyGoal) -> Double? {
        goal == .grounding ? value(goal, on: .now)
            : health.keep("goal \(goal.rawValue) \(age ?? 0)") { value(goal, on: .now) }
    }

    /// The goal's value for a day: the day's total, training minutes from the workouts, the pulse minutes or calm hours
    /// from the watch's pulse, the day's HRV, the chapters heard, or the night that ended that morning. nil where
    /// nothing was recorded.
    private func value(_ goal: DailyGoal, on day: Date) -> Double? {
        switch goal {
        case .grounding:
            return GroundingStore.shared.log.value(on: day, calendar: calendar)
        case .calm:
            let start = calendar.startOfDay(for: day)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            let samples = health.pulse(from: start, to: end.addingTimeInterval(PulseZones.reach))
            return CalmPulse.hours(on: start, samples, calendar: calendar)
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
        ("Aktivitetsindex", "Hur nära du kommer dina dagliga mål, från 0 till 100. Steg mot 10 000 och aktiv energi mot 500 kcal ger upp till 35 poäng var och träning mot 30 minuter upp till 30. Ett mått som saknas räknas bort och de andra väger mer. För en vecka eller månad är det snittet av hela dagar; dagen som pågår räknas inte."),
        ("Återhämtningsindex", "Hur återhämtad kroppen är på morgonen, från 0 till 100. HRV ger 40 poäng och vilopuls 25, jämfört med ditt eget normala, och nattens sömn 35. På din normala nivå ger HRV och vilopuls 75 poäng var."),
        ("Ditt normala", "Snittet av upp till 30 dagar före. Finns färre än fyra mätningar används alla dagar som finns."),
        ("HRV", "Variationen i tid mellan hjärtslagen (SDNN). Högre än normalt tyder på god återhämtning; lägre kan komma av hård träning, stress, alkohol eller en begynnande infektion. 20 % över det normala ger full poäng."),
        ("Vilopuls", "Pulsen i vila. Några slag över det normala är ofta ett tidigt tecken på belastning. 5 % över det normala ger 50 poäng och 5 % under ger full poäng."),
        ("Sömn", "Längden från 4 till 8 timmar ger upp till 70 poäng och djup sömn och REM upp till 40 % av natten upp till 30. Utan sömnstadier räknas bara längden."),
        ("Dagens mål för återhämtning", "Fyra mål för det autonoma nervsystemet. Sömn: åtta timmar. Grounding: ett kapitel om dagen, lyssnat från början till slut med ljud. Vilopuls: åtta timmar med puls mellan 40 och 70, sju timmars sömn och en lugn timme. HRV: minst ditt normala, snittet de senaste 30 dagarna minus en halv standardavvikelse."),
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
    case steps, energy, distance, pulse, training, sleep, grounding, calm, hrv

    var id: Self { self }

    /// Fysisk aktivitet's goals, and Återhämtning's for the autonomic nervous system.
    static let physical: [DailyGoal] = [.steps, .energy, .distance, .pulse, .training]
    static let recovery: [DailyGoal] = [.sleep, .grounding, .calm, .hrv]

    /// The goals the trend can show; sleep has its own page behind its column under Återhämtning.
    static let trendChoices: [DailyGoal] = [.steps, .energy, .distance, .training]

    var title: String {
        switch self {
        case .steps: "Steg"
        case .energy: "Energi"
        case .distance: "Distans"
        case .pulse: "Pulsminuter"
        case .training: "Träning"
        case .sleep: "Sömn"
        case .grounding: "Grounding"
        case .calm: "Vilopuls"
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
        case .grounding: "kapitel"
        case .sleep, .calm: "tim"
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
        case .grounding: "brain.head.profile"
        case .calm: "heart.circle"
        case .hrv: "waveform.path.ecg"
        }
    }

    /// Everyday goals, until the patient can set their own.
    var target: Double {
        switch self {
        case .steps: 10_000
        case .energy: 500
        case .distance: 8
        case .pulse: PulseZones.goal
        case .training: 30
        case .sleep: 8
        case .grounding: 1
        case .calm: CalmPulse.goal
        case .hrv: 50
        }
    }

    /// Muted, solid colours: one per goal, nothing glowing.
    var color: Color {
        switch self {
        case .steps: BalancePalette.steps
        case .energy: BalancePalette.energy
        case .distance: BalancePalette.distance
        case .pulse: DailyGoalPage.pulse.main
        case .training: BalancePalette.training
        case .sleep: BalancePalette.sleep
        case .grounding: DailyGoalPage.grounding.main
        case .calm: DailyGoalPage.calm.main
        case .hrv: DailyGoalPage.hrv.main
        }
    }

    /// The page of its own a goal opens, where it has one.
    var page: DailyGoalPage? {
        switch self {
        case .steps: .steps
        case .energy: .energy
        case .distance: .distance
        case .pulse: .pulse
        case .grounding: .grounding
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
        case .training, .grounding, .calm, .hrv: nil
        }
    }

    /// The goal's value on a day of the log.
    func value(in day: BalanceDay) -> Double? {
        switch self {
        case .steps: day.steps
        case .energy: day.energy
        case .distance: day.distance
        case .training: day.training
        case .sleep: day.sleep
        case .hrv: day.hrv
        case .pulse, .grounding, .calm: nil
        }
    }

    func format(_ value: Double) -> String {
        switch self {
        case .distance, .sleep, .calm: value.formatted(.number.precision(.fractionLength(1)).locale(.swedish))
        case .grounding: value.formatted(.number.precision(.fractionLength(0...1)).locale(.swedish))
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

/// A goal as a column: the top is the goal and the fill is the day so far, capped by a tick that marks where you are.
/// The tick starts at the bottom in the morning and rises with the fill. Past the goal the column is full, the tick
/// sits on top and a small mark shows the goal is reached.
private struct GoalColumn: View {
    let goal: DailyGoal
    let value: Double?
    let target: Double
    let grown: CGFloat

    private let height: CGFloat = 112
    private let width: CGFloat = 22

    var body: some View {
        let progress = value.map { $0 / target } ?? 0
        let fill = min(progress, 1) * grown
        VStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(goal.color.opacity(0.12))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(goal.color)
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
                Image(systemName: goal.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(goal.color)
                    .frame(height: 14)
                Text(value == nil ? "—" : "\(Int((progress * 100).rounded())) %")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(goal.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(goal.title): \(value.map { "\(goal.format($0)) av \(goal.format(target)) \(goal.unit)" } ?? "ingen mätning")")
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
