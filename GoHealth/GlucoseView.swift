import SwiftUI

/**
 Blodsocker, under Intag: the value now and where it is heading, the last 24 hours with the meals, the time in each
 range against the consensus targets, every measure, the profile over the day, how each meal moved the glucose, the low
 and high periods, the days, this week against the last and the glucose score. The readings stay on this iPhone.
 */
struct GlucoseDashboard: View {
    @ObservedObject var store: GlucoseStore
    @ObservedObject var meals: MealStore
    let reference: NutritionReference
    var isBeta = false

    private enum Span: String, CaseIterable {
        case today = "Idag"
        case week = "7 dagar"
        case fortnight = "14 dagar"
    }

    private struct MealSelection: Identifiable { let id: UUID }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var span = Span.fortnight
    @State private var grown: CGFloat = 0
    @State private var openedMeal: MealSelection?
    @State private var showsAllResponses = false
    @State private var showsMeasures = false
    @State private var targetSelection: String?

    var body: some View {
        let now = Date.now
        VStack(alignment: .leading, spacing: 12) {
            switch store.status {
            case .unknown, .loading where store.readings.isEmpty:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .goalPanel()
            case .needsAccess:
                connectPanel
            case .failed(let message) where store.readings.isEmpty:
                failedPanel(message)
            default:
                if store.readings.isEmpty {
                    noReadingsPanel
                } else {
                    // Everything heavy once per update, shared by the panels.
                    let log = store.log
                    let range = interval(log, now: now)
                    let spanStats = log.stats(in: range)
                    let fortnight = log.lastDays(14, now: now)
                    let fortnightStats = span == .fortnight ? spanStats : log.stats(in: fortnight)
                    let events = log.events(in: fortnight)
                    let responses = log.responses(to: meals.meals)
                    currentPanel(log, now: now)
                    dayPanel(log, now: now)
                    rangePanel(spanStats)
                    measuresPanel(spanStats, events: events.filter { $0.end > range.start })
                    profilePanel(log, now: now)
                    responsesPanel(responses, now: now)
                    eventsPanel(events)
                    daysPanel(log, now: now)
                    weekPanel(log, responses: responses, now: now)
                    scorePanel(fortnightStats)
                }
            }
            footnote
        }
        .task { await store.prepare() }
        .onAppear {
            store.startObserving()
            guard grown < 1 else { return }
            if reduceMotion { grown = 1 } else { withAnimation(.easeOut(duration: 0.9)) { grown = 1 } }
        }
        .onDisappear { store.stopObserving() }
        .sheet(item: $openedMeal) { selection in
            MealDetailView(store: meals, mealID: selection.id, reference: reference, glucose: store.log)
        }
        .sheet(isPresented: $showsMeasures) { GlucoseMeasuresView() }
    }

    private func interval(_ log: GlucoseLog, now: Date) -> DateInterval {
        switch span {
        case .today: log.today(now: now)
        case .week: log.lastDays(7, now: now)
        case .fortnight: log.lastDays(14, now: now)
        }
    }

    // MARK: Connect and empty

    private var connectPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "drop.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(KostPalette.poor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Koppla din blodsockersensor")
                        .font(.headline)
                    Text("Sensorn på vänster axel mäter blodsockret hela tiden. GoHealth läser värdena från Apple Hälsa.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                step(1, "Sätt sensorn på vänster axel", "Den mäter dygnet runt, även när du sover.")
                step(2, "Låt sensorns app dela till Apple Hälsa", "Slå på blodsocker under Apple Hälsa i sensorns app.")
                step(3, "Ge GoHealth läsbehörighet", "Värdena stannar på din iPhone.")
            }
            Button {
                Task { await store.connect() }
            } label: {
                Text("Hämta blodsocker från Apple Hälsa")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(.white)
                    .background(GoalStyle.ink, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .goalPanel()
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(GoalStyle.ink, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var noReadingsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Inga blodsockervärden ännu", systemImage: "drop")
                .font(.subheadline.weight(.semibold))
            Text("Kontrollera att sensorns app delar blodsocker till Apple Hälsa och att GoHealth får läsa det under Inställningar → Hälsa → Dataåtkomst och enheter → GoHealth.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Försök igen") { Task { await store.connect() } }
                .buttonStyle(.bordered)
                .tint(GoalStyle.ink)
        }
        .goalPanel()
    }

    private func failedPanel(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Blodsockret kunde inte läsas", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold))
            Text(message).font(.footnote).foregroundStyle(.secondary)
            Button("Försök igen") { Task { await store.load() } }
                .buttonStyle(.bordered)
                .tint(GoalStyle.ink)
        }
        .goalPanel()
    }

    // MARK: Now

    private func currentPanel(_ log: GlucoseLog, now: Date) -> some View {
        let latest = log.latest
        let trend = log.trend(now: now)
        let age = latest.map { now.timeIntervalSince($0.date) } ?? .infinity
        let fresh = age < 20 * 60
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Blodsocker nu")
                Spacer()
                Label("Sensor · vänster axel", systemImage: "dot.radiowaves.left.and.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let latest {
                HStack(alignment: .center, spacing: 14) {
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(glucoseNumber(latest.mmol))
                            .font(.system(size: 52, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(fresh ? GoalStyle.ink : .secondary)
                        Text("mmol/L")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if let trend, fresh {
                        VStack(spacing: 4) {
                            HStack(spacing: -4) {
                                Image(systemName: trend.symbol)
                                if trend.isFast { Image(systemName: trend.symbol) }
                            }
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(GlucosePalette.value(latest.mmol), in: Circle())
                            Text(trend.title)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(trend.title)
                    }
                }
                let band = GlucoseBand.of(latest.mmol)
                HStack(spacing: 6) {
                    Circle().fill(GlucosePalette.band(band)).frame(width: 8, height: 8)
                    Text(fresh ? "\(band.title) (\(band.range))" : "Senaste värdet")
                        .font(.footnote.weight(.semibold))
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(ageText(age, at: latest.date))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                if let source = store.sourceName {
                    Text("Från \(source) via Apple Hälsa")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .goalPanel()
        .accessibilityElement(children: .combine)
    }

    private func ageText(_ age: TimeInterval, at date: Date) -> String {
        let minutes = Int(age / 60)
        if minutes < 1 { return "nyss" }
        if minutes < 60 { return "för \(minutes) min sedan" }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(kostLocale))
    }

    // MARK: The last day

    private func dayPanel(_ log: GlucoseLog, now: Date) -> some View {
        let start = now.addingTimeInterval(-24 * 3600)
        let readings = log.readings(in: DateInterval(start: start, end: now.addingTimeInterval(1)))
        let dayMeals = meals.meals.filter { $0.date >= start && $0.date <= now }
        let today = log.stats(in: log.today(now: now))
        let highest = log.readings(in: log.today(now: now)).max { $0.mmol < $1.mmol }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Senaste 24 timmarna")
                Spacer()
                Text("Dra för att se ett värde")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            GlucoseDayChart(readings: readings, meals: dayMeals, start: start, end: now)
                .frame(height: 200)
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(KostPalette.good.opacity(0.14)).frame(width: 12, height: 9)
                    Text("Målområde 3,9–10,0, snävt till 7,8")
                }
                Spacer(minLength: 0)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            if let today {
                HStack(spacing: 8) {
                    tile("I målområdet idag", "\(Int((today.inRange * 100).rounded())) %", nil)
                    tile("Medel idag", glucoseNumber(today.mean), "mmol/L")
                    tile("Högst idag", highest.map { glucoseNumber($0.mmol) } ?? "–",
                         highest.map { "kl. \($0.date.formatted(.dateTime.hour().minute().locale(kostLocale)))" })
                }
            }
        }
        .goalPanel()
    }

    private func tile(_ title: String, _ value: String, _ unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(.headline)
                .monospacedDigit()
            if let unit {
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Time in ranges

    private func spanPicker() -> some View {
        HStack(spacing: 0) {
            ForEach(Span.allCases, id: \.self) { choice in
                let selected = choice == span
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { span = choice }
                } label: {
                    Text(choice.rawValue)
                        .font(.footnote.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? GoalStyle.ink : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 30)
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

    private func rangePanel(_ stats: GlucoseStats?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            KostSectionLabel("Tid i målområdet")
            spanPicker()
            if let stats {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text("\(Int((stats.inRange * 100).rounded())) %")
                        .font(.system(size: 40, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("mellan 3,9 och 10,0")
                            .font(.subheadline.weight(.semibold))
                        Text("Målet är över 70 % av tiden")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)

                GeometryReader { geometry in
                    HStack(spacing: 2) {
                        ForEach(GlucoseBand.allCases.reversed()) { band in
                            let share = stats.shares[band] ?? 0
                            if share > 0 {
                                Rectangle()
                                    .fill(GlucosePalette.band(band))
                                    .frame(width: max(3, (geometry.size.width - 8) * CGFloat(share) * grown))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .frame(height: 14)
                .accessibilityHidden(true)

                VStack(spacing: 8) {
                    ForEach(GlucoseBand.allCases.reversed()) { band in
                        rangeRow(band, stats: stats)
                    }
                }

                Divider()
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Snävt område 3,9–7,8")
                            .font(.footnote.weight(.semibold))
                        Text("Utan diabetes ligger blodsockret här ungefär 96 % av tiden.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Text("\(Int((stats.tightShare * 100).rounded())) %")
                        .font(.headline)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                if !stats.isSufficient && span != .today {
                    Label("Sensorn har data för \(Int((stats.coverage * 100).rounded())) % av tiden. Måtten blir säkrare från 70 %.",
                          systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Inga värden för perioden.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }

    private func rangeRow(_ band: GlucoseBand, stats: GlucoseStats) -> some View {
        let share = stats.shares[band] ?? 0
        let met = band.meetsTarget(stats.shares)
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(GlucosePalette.band(band)).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(band.title)
                    .font(.footnote)
                Text(band.range)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(share > 0 && share < 0.005 ? "< 1 %" : "\(Int((share * 100).rounded())) %")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
            HStack(spacing: 4) {
                Image(systemName: met ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(met ? KostPalette.good : KostPalette.low)
                Text(band.targetLabel)
                    .foregroundStyle(.secondary)
            }
            .font(.caption2)
            .frame(width: 84, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(band.title), \(band.range): \(Int((share * 100).rounded())) procent, mål \(band.targetLabel), \(met ? "uppnått" : "inte uppnått")")
    }

    // MARK: Every measure

    private func measuresPanel(_ stats: GlucoseStats?, events: [GlucoseEvent]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Nyckeltal")
                Spacer()
                Button { showsMeasures = true } label: {
                    Label("Om måtten", systemImage: "info.circle")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(GoalStyle.ink)
            }
            if let stats {
                let targets = GlucoseTarget.make(stats)
                TargetWheel(entries: targets, selection: $targetSelection, grown: grown) {
                    targetCenter(targets)
                }
                .frame(maxWidth: 340)
                .frame(maxWidth: .infinity)
                targetLegend

                Divider()
                levelsRow(stats)
                Divider()
                gmiRow(stats)
                Divider()
                variationRow(stats)
                Divider()
                riskRow(stats)
                Divider()
                HStack(spacing: 8) {
                    let lows = events.filter(\.isLow).count, highs = events.filter { !$0.isLow }.count
                    chip(symbol: "arrow.down", color: lows == 0 ? KostPalette.good : GlucosePalette.band(.low),
                         value: "\(lows)", title: lows == 1 ? "låg period" : "låga perioder")
                    chip(symbol: "arrow.up", color: highs == 0 ? KostPalette.good : GlucosePalette.band(.high),
                         value: "\(highs)", title: highs == 1 ? "hög period" : "höga perioder")
                    chip(symbol: "dot.radiowaves.left.and.right",
                         color: stats.isSufficient ? KostPalette.good : KostPalette.low,
                         value: "\(Int((stats.coverage * 100).rounded())) %",
                         title: "\(stats.count.formatted(.number.locale(kostLocale))) värden")
                }
            }
        }
        .goalPanel()
    }

    @ViewBuilder
    private func targetCenter(_ targets: [GlucoseTarget]) -> some View {
        if let selected = targets.first(where: { $0.id == targetSelection }) {
            VStack(spacing: 1) {
                Text(selected.title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(selected.value)
                    .font(.system(size: 20, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(KostPalette.status(selected.ratio))
                Text("Mål \(selected.goal)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        } else {
            let met = targets.filter(\.met).count
            VStack(spacing: 0) {
                Text("\(met)/\(targets.count)")
                    .font(.system(size: 28, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("mål nådda")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var targetLegend: some View {
        HStack(spacing: 10) {
            ForEach([(KostPalette.good, "Når målet"), (KostPalette.fair, "Nära"), (KostPalette.low, "En bit ifrån"),
                     (KostPalette.poor, "Långt ifrån")], id: \.1) { color, title in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
                    Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Circle()
                    .strokeBorder(GoalStyle.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .frame(width: 10, height: 10)
                Text("Mål").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .minimumScaleFactor(0.8)
        .accessibilityHidden(true)
    }

    private func rowHeader(_ title: String, value: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.subheadline.weight(.medium))
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            if let detail {
                Text(detail)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The bands of the consensus report as zones on a glucose scale.
    private var glucoseZones: [GlucoseScale.Zone] {
        [.init(from: 2, to: 3.0, color: GlucosePalette.band(.veryLow)),
         .init(from: 3.0, to: GlucoseBand.lowLimit, color: GlucosePalette.band(.low)),
         .init(from: GlucoseBand.lowLimit, to: GlucoseBand.highLimit, color: GlucosePalette.band(.inRange)),
         .init(from: GlucoseBand.highLimit, to: 13.9, color: GlucosePalette.band(.high)),
         .init(from: 13.9, to: 16, color: GlucosePalette.band(.veryHigh))]
    }

    /// The lowest to the highest value, the mean with one standard deviation each side, and the night.
    private func levelsRow(_ stats: GlucoseStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            rowHeader("Nivåer", value: glucoseNumber(stats.mean), detail: "mmol/L i snitt")
            GlucoseScale(range: 2...16, zones: glucoseZones,
                         span: stats.lowest...max(stats.lowest, stats.highest),
                         band: max(2, stats.mean - stats.sd)...(stats.mean + stats.sd),
                         markers: [.init(value: stats.mean)]
                            + (stats.nightMean.map { [.init(value: $0, color: Color(red: 0.36, green: 0.33, blue: 0.62), size: 10, symbol: "moon.fill")] } ?? []),
                         ticks: [(3.9, "3,9"), (7.8, "7,8"), (10, "10,0"), (13.9, "13,9")], grown: grown)
                .padding(.top, 10)
            levelsLegend(night: stats.nightMean != nil)
            HStack(spacing: 0) {
                levelStat("Lägst", glucoseNumber(stats.lowest))
                levelStat("Natt 00–06", stats.nightMean.map(glucoseNumber) ?? "–")
                levelStat("± 1 SD", "\(glucoseNumber(max(0, stats.mean - stats.sd)))–\(glucoseNumber(stats.mean + stats.sd))")
                levelStat("Högst", glucoseNumber(stats.highest))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Medelvärde \(glucoseNumber(stats.mean)), lägst \(glucoseNumber(stats.lowest)), högst \(glucoseNumber(stats.highest)) millimol per liter")
    }

    private func levelsLegend(night: Bool) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                Capsule().fill(GlucosePalette.band(.inRange)).frame(width: 14, height: 5)
                Text("Lägst–högst")
            }
            HStack(spacing: 4) {
                Capsule().strokeBorder(GoalStyle.ink.opacity(0.75), lineWidth: 1.2).frame(width: 14, height: 8)
                Text("± 1 SD")
            }
            HStack(spacing: 4) {
                Circle().fill(GoalStyle.ink).frame(width: 7, height: 7)
                Text("Snitt")
            }
            if night {
                HStack(spacing: 3) {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(Color(red: 0.36, green: 0.33, blue: 0.62))
                    Text("Natt")
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func levelStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// GMI on the HbA1c scale: under 42 mmol/mol is normal in Sweden, 48 and above the level for diabetes.
    private func gmiRow(_ stats: GlucoseStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            rowHeader("GMI, beräknat HbA1c", value: "\(Int(stats.gmiMmolMol.rounded())) mmol/mol",
                      detail: stats.gmiPercent.formatted(.number.precision(.fractionLength(1)).locale(kostLocale)) + " %")
            GlucoseScale(range: 30...65,
                         zones: [.init(from: 30, to: 42, color: KostPalette.good),
                                 .init(from: 42, to: 48, color: KostPalette.low),
                                 .init(from: 48, to: 65, color: KostPalette.poor)],
                         markers: [.init(value: stats.gmiMmolMol, color: KostPalette.status(42 / max(stats.gmiMmolMol, 1)))],
                         ticks: [(36, "Normalt"), (45, "42–47"), (56.5, "48 och över")], grown: grown)
            Text("Uppskattat från medelvärdet. Ett HbA1c-prov kan skilja sig.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    /// The coefficient of variation against the consensus ceiling, with the spread and the swings.
    private func variationRow(_ stats: GlucoseStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            rowHeader("Jämnhet", value: "\(Int(stats.cv.rounded())) %", detail: "variation (CV)")
            GlucoseScale(range: 0...50,
                         zones: [.init(from: 0, to: 36, color: KostPalette.good),
                                 .init(from: 36, to: 50, color: KostPalette.low)],
                         markers: [.init(value: stats.cv, color: stats.cv <= 36 ? KostPalette.good : KostPalette.low)],
                         ticks: [(0, "0"), (36, "36 % mål"), (50, "50")], grown: grown)
            Text("Standardavvikelse \(glucoseNumber(stats.sd)) · svängningar (MAGE) \(stats.mage.map(glucoseNumber) ?? "–") mmol/L")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    /// The Glycemia Risk Index on its five zones.
    private func riskRow(_ stats: GlucoseStats) -> some View {
        let colors = [KostPalette.good, KostPalette.fair, KostPalette.low, GlucosePalette.band(.veryHigh), KostPalette.poor]
        return VStack(alignment: .leading, spacing: 10) {
            rowHeader("Riskindex (GRI)", value: "\(Int(stats.gri.rounded()))", detail: "zon \(stats.griZone)")
            GlucoseScale(range: 0...100,
                         zones: (0..<5).map { .init(from: Double($0) * 20, to: Double($0 + 1) * 20, color: colors[$0]) },
                         markers: [.init(value: stats.gri, color: colors[min(4, Int(stats.gri / 20))])],
                         ticks: ["A", "B", "C", "D", "E"].enumerated().map { (Double($0.offset) * 20 + 10, $0.element) },
                         grown: grown)
            Text("Väger ihop tiden med låga och höga värden. Zon A är lägst risk.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    /// The title gets the whole width under the figure, so every chip keeps the same type size.
    private func chip(symbol: String, color: Color, value: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(color, in: Circle())
                Text(value)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: The profile

    private func profilePanel(_ log: GlucoseLog, now: Date) -> some View {
        let points = log.profile(in: log.lastDays(14, now: now))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Dygnsprofil")
                Spacer()
                Text("14 dagar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if points.isEmpty {
                Text("Profilen visas när sensorn har mätt i minst ett dygn.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                GlucoseProfileChart(points: points)
                    .frame(height: 180)
                HStack(spacing: 12) {
                    legendSwatch(GoalStyle.ink, "Median", line: true)
                    legendSwatch(GoalStyle.ink.opacity(0.3), "Hälften av värdena")
                    legendSwatch(GoalStyle.ink.opacity(0.12), "9 av 10")
                    Spacer(minLength: 0)
                }
                .accessibilityHidden(true)
                Text("Hur ditt blodsocker brukar ligga vid varje tid på dygnet, från alla dagar tillsammans.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .goalPanel()
    }

    private func legendSwatch(_ color: Color, _ title: String, line: Bool = false) -> some View {
        HStack(spacing: 4) {
            if line {
                Capsule().fill(color).frame(width: 12, height: 2.5)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 12, height: 9)
            }
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: Meals

    private func responsesPanel(_ all: [(meal: Meal, response: MealGlucoseResponse)], now: Date) -> some View {
        let week = all.filter { now.timeIntervalSince($0.meal.date) <= 7 * 86_400 }
        let shown = showsAllResponses ? Array(all.prefix(20)) : Array(all.prefix(4))
        // The same dish photographed more than once gets its average answer.
        let byTitle = Dictionary(grouping: all) { $0.meal.title }
            .map { title, items in
                (title: title, rise: items.map(\.response.rise).reduce(0, +) / Double(items.count), count: items.count,
                 meal: items[0].meal)
            }
            .sorted { $0.rise > $1.rise }
        let sizes = Dictionary(grouping: week) { $0.response.size }.mapValues(\.count)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Måltiderna och blodsockret")
                Spacer()
                Text("\(week.count) senaste veckan")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if all.isEmpty {
                Text("Fotografera dina måltider under Kost, så ser du här hur blodsockret svarar på varje måltid.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if !week.isEmpty {
                    GeometryReader { geometry in
                        HStack(spacing: 2) {
                            ForEach([MealGlucoseResponse.Size.small, .moderate, .large], id: \.self) { size in
                                let count = sizes[size] ?? 0
                                if count > 0 {
                                    Rectangle()
                                        .fill(GlucosePalette.size(size))
                                        .frame(width: (geometry.size.width - 4) * CGFloat(count) / CGFloat(week.count) * grown)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .frame(height: 10)
                    .accessibilityHidden(true)
                    HStack(spacing: 12) {
                        ForEach([MealGlucoseResponse.Size.small, .moderate, .large], id: \.self) { size in
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 2).fill(GlucosePalette.size(size)).frame(width: 9, height: 9)
                                Text("\(size.title.replacingOccurrences(of: " svar", with: "")) \(sizes[size] ?? 0)")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Senaste veckan: \(sizes[.small] ?? 0) små, \(sizes[.moderate] ?? 0) måttliga och \(sizes[.large] ?? 0) stora svar")
                }

                VStack(spacing: 10) {
                    ForEach(shown, id: \.meal.id) { item in
                        Button { openedMeal = MealSelection(id: item.meal.id) } label: {
                            responseRow(item.meal, item.response, now: now)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if all.count > 4 {
                    Button(showsAllResponses ? "Visa färre" : "Visa fler") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { showsAllResponses.toggle() }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(GoalStyle.ink)
                    .frame(maxWidth: .infinity)
                }

                if byTitle.count >= 4 {
                    Divider()
                    HStack(alignment: .top, spacing: 12) {
                        ranking("Störst svar", Array(byTitle.prefix(3)))
                        ranking("Jämnast", Array(byTitle.suffix(3).reversed()))
                    }
                }
                Text("Svaret är hur mycket blodsockret steg från nivån före måltiden. Under 2 mmol/L räknas som litet, över 3 som stort.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .goalPanel()
    }

    private func responseRow(_ meal: Meal, _ response: MealGlucoseResponse, now: Date) -> some View {
        let ongoing = response.minutesBack == nil && now.timeIntervalSince(meal.date) < 3 * 3600
        return HStack(spacing: 12) {
            MealThumbnail(meal: meal, photo: meals.photo(for: meal), size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(dayName(meal.date)) \(meal.date.formatted(.dateTime.hour().minute().locale(kostLocale))) · topp \(glucoseNumber(response.peak))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            MealResponseSparkline(response: response)
                .frame(width: 56, height: 26)
            VStack(alignment: .trailing, spacing: 0) {
                Text("+\(glucoseNumber(response.rise))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(GlucosePalette.size(response.size))
                Text(ongoing ? "pågår" : "mmol/L")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 46, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(meal.title): blodsockret steg \(glucoseNumber(response.rise)) till \(glucoseNumber(response.peak)), \(response.size.title)")
        .accessibilityAddTraits(.isButton)
    }

    private func ranking(_ title: String, _ items: [(title: String, rise: Double, count: Int, meal: Meal)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(items, id: \.title) { item in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(item.title)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer(minLength: 2)
                    Text("+\(glucoseNumber(item.rise))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(GlucosePalette.size(item.rise < 2 ? .small : item.rise < 3 ? .moderate : .large))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func dayName(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Idag" }
        if calendar.isDateInYesterday(date) { return "Igår" }
        let text = date.formatted(.dateTime.weekday(.abbreviated).locale(kostLocale))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: Events

    private func eventsPanel(_ events: [GlucoseEvent]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Låga och höga perioder")
                Spacer()
                Text("14 dagar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if events.isEmpty {
                Label("Inga perioder under 3,9 eller över 10,0", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(KostPalette.good)
            } else {
                ForEach(events.prefix(8)) { event in
                    HStack(spacing: 10) {
                        Image(systemName: event.isLow ? "arrow.down" : "arrow.up")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(GlucosePalette.band(event.band), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(event.title) i \(glucoseDuration(event.minutes))")
                                .font(.footnote.weight(.semibold))
                            Text("\(dayName(event.start)) \(event.start.formatted(.dateTime.hour().minute().locale(kostLocale))) · \(event.isLow ? "lägst" : "högst") \(glucoseNumber(event.extreme))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
                if events.contains(where: \.isLow) {
                    Text("Låga värden på natten kan också komma av att du legat på sensorn.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .goalPanel()
    }

    // MARK: Days

    private func daysPanel(_ log: GlucoseLog, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Dag för dag")
                Spacer()
                Text("Lägst till högst och medel")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            GlucoseDaysChart(days: log.days(14, now: now))
                .frame(height: 160)
        }
        .goalPanel()
    }

    // MARK: The week

    private struct WeekRow: Identifiable {
        let title: String
        let last: String
        let this: String
        let change: Double?
        /// True where lower is better; nil where neither is.
        let lowerIsBetter: Bool?
        var id: String { title }
    }

    private func weekPanel(_ log: GlucoseLog, responses: [(meal: Meal, response: MealGlucoseResponse)],
                           now: Date) -> some View {
        let thisWeek = log.thisWeek(now: now), lastWeek = log.lastWeek(now: now)
        let this = log.stats(in: thisWeek), last = log.stats(in: lastWeek)
        func rises(_ interval: DateInterval) -> Double? {
            let items = responses.filter { $0.meal.date >= interval.start && $0.meal.date < interval.end }
            return items.isEmpty ? nil : items.map(\.response.rise).reduce(0, +) / Double(items.count)
        }
        let thisRise = rises(thisWeek), lastRise = rises(lastWeek)
        func percent(_ value: Double?) -> String { value.map { "\(Int(($0 * 100).rounded())) %" } ?? "–" }
        func number(_ value: Double?) -> String { value.map(glucoseNumber) ?? "–" }
        func change(_ a: Double?, _ b: Double?) -> Double? {
            guard let a, let b, b != 0 else { return nil }
            return a - b
        }
        let rows = [
            WeekRow(title: "Medelvärde", last: number(last?.mean), this: number(this?.mean),
                    change: change(this?.mean, last?.mean), lowerIsBetter: nil),
            WeekRow(title: "I målområdet", last: percent(last?.inRange), this: percent(this?.inRange),
                    change: change(this?.inRange, last?.inRange).map { $0 * 100 }, lowerIsBetter: false),
            WeekRow(title: "Snävt område", last: percent(last?.tightShare), this: percent(this?.tightShare),
                    change: change(this?.tightShare, last?.tightShare).map { $0 * 100 }, lowerIsBetter: false),
            WeekRow(title: "Variation (CV)", last: last.map { "\(Int($0.cv.rounded())) %" } ?? "–",
                    this: this.map { "\(Int($0.cv.rounded())) %" } ?? "–",
                    change: change(this?.cv, last?.cv), lowerIsBetter: true),
            WeekRow(title: "Svar efter måltid", last: number(lastRise), this: number(thisRise),
                    change: change(thisRise, lastRise), lowerIsBetter: true)
        ]
        return VStack(alignment: .leading, spacing: 12) {
            KostSectionLabel("Veckan mot förra veckan")
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("")
                    Text("Förra").gridColumnAlignment(.trailing)
                    Text("Denna").gridColumnAlignment(.trailing)
                    Text("").gridColumnAlignment(.trailing)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                ForEach(rows) { row in
                    GridRow {
                        Text(row.title)
                            .font(.footnote)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.last)
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text(row.this)
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                        changeLabel(row)
                    }
                }
            }
        }
        .goalPanel()
    }

    private func changeLabel(_ row: WeekRow) -> some View {
        let text: String = {
            guard let change = row.change else { return "–" }
            let small = row.title.contains("område") ? abs(change) < 0.5 : abs(change) < 0.05
            if small { return "±0" }
            let value = row.title.contains("område") || row.title.contains("CV")
                ? "\(Int(abs(change).rounded()))" : glucoseNumber(abs(change))
            return "\(change > 0 ? "+" : "−")\(value)"
        }()
        let color: Color = {
            guard let change = row.change, let lowerIsBetter = row.lowerIsBetter, text != "±0" else { return .secondary }
            return (lowerIsBetter ? change < 0 : change > 0) ? KostPalette.good : KostPalette.poor
        }()
        return Text(text)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .frame(minWidth: 40, alignment: .trailing)
    }

    // MARK: The score

    private func scorePanel(_ stats: GlucoseStats?) -> some View {
        let score = stats.flatMap(GlucoseScore.make)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Blodsockerbetyg")
                Spacer()
                Text("Senaste 14 dagarna")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let score {
                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    HStack(alignment: .lastTextBaseline, spacing: 2) {
                        Text("\(score.total)")
                            .font(.system(size: 44, weight: .semibold))
                            .monospacedDigit()
                        Text("/100")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(score.rating)
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                VStack(spacing: 12) {
                    ForEach(score.factors) { factor in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(factor.title)
                                    .font(.footnote.weight(.medium))
                                Spacer(minLength: 8)
                                Text(factor.value)
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            GeometryReader { geometry in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(KostPalette.track)
                                    Capsule()
                                        .fill(KostPalette.status(factor.share / 0.85))
                                        .frame(width: geometry.size.width * CGFloat(factor.share) * grown)
                                }
                            }
                            .frame(height: 5)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(factor.title): \(factor.value)")
                    }
                }
                Text("Betyget väger risken för höga och låga värden, tiden i det snäva området och hur jämnt blodsockret är. Det ingår i ditt Hälsobetyg.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Betyget visas när sensorn har mätt i minst två timmar.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }

    // MARK: Footnote

    private var footnote: some View {
        VStack(spacing: 8) {
            Text("Mål och mått enligt den internationella konsensusen för kontinuerlig glukosmätning (Battelino m.fl., Diabetes Care 2019).")
            Text("Använd sensorns egen app för larm och beslut om behandling. GoHealth ersätter inte råd från vården.")
            if isBeta { Text("Testdata") }
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

/// What each measure means, in plain Swedish.
struct GlucoseMeasuresView: View {
    @Environment(\.dismiss) private var dismiss

    private let measures: [(String, String)] = [
        ("Tid i målområdet", "Andelen av tiden med blodsocker mellan 3,9 och 10,0 mmol/L. Målet vid diabetes är över 70 %. Utan diabetes ligger de flesta nära 100 %."),
        ("Snävt område", "Andelen av tiden mellan 3,9 och 7,8 mmol/L, det område där blodsockret ligger utan diabetes. Där ligger man ungefär 96 % av tiden."),
        ("Lågt och mycket lågt", "Under 3,9 respektive under 3,0 mmol/L. Målet är under 4 % respektive under 1 % av tiden."),
        ("Högt och mycket högt", "Över 10,0 respektive över 13,9 mmol/L. Målet är under 25 % respektive under 5 % av tiden."),
        ("Medelvärde", "Genomsnittet av alla värden, vägt efter tid."),
        ("GMI, beräknat HbA1c", "Ett beräknat långtidsvärde från medelvärdet, i samma enhet som HbA1c i blodprov. Kan skilja sig från ett riktigt HbA1c."),
        ("Variation (CV)", "Standardavvikelsen delat med medelvärdet. Högst 36 % räknas som stabilt."),
        ("Svängningar (MAGE)", "Den genomsnittliga storleken på svängningar som är större än en standardavvikelse."),
        ("Riskindex (GRI)", "Glycemia Risk Index väger ihop tiden med låga och höga värden till ett tal mellan 0 och 100. Zon A är lägst risk, zon E högst."),
        ("Låga och höga perioder", "Minst 15 minuter i följd under 3,9 eller över 10,0 mmol/L."),
        ("Svar efter måltid", "Hur mycket blodsockret steg från nivån före måltiden, när toppen kom och när det var tillbaka."),
        ("Dygnsprofil", "Alla dagar lagda på varandra: linjen är medianen, det mörkare fältet där hälften av värdena ligger och det ljusare där nio av tio ligger."),
        ("Sensordata", "Hur stor del av tiden sensorn har mätt. Måtten blir tillförlitliga från 70 % av 14 dagar.")
    ]

    var body: some View {
        NavigationStack {
            List(measures, id: \.0) { title, text in
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(text).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
            .navigationTitle("Om måtten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klar") { dismiss() }
                }
            }
        }
    }
}
