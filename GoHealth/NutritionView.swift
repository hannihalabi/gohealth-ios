import Charts
import SwiftUI

/**
 Kost, under Intag: the patient photographs a meal, AI estimates what is on the plate and its nutrients, and the page
 shows the day, every vitamin and mineral against the Nordic recommendations with and without DH4, what DH4 adds, the
 limits, this week against the last, the diet score and the meals. The meals stay on this iPhone. Intag holds the
 scrolling and the page's background.
 */
struct NutritionDashboard: View {
    @ObservedObject var store: MealStore
    @ObservedObject var supplements: SupplementStore
    let reference: NutritionReference
    /// The sensor's readings, for a meal's glucose answer.
    var glucose: GlucoseLog? = nil
    /// The nights and Vp(natt), to put beside the food of the day before.
    var nights: [SleepNight] = []
    var nightPulse: [Date: Double] = [:]
    /// False when the profile lacks sex or age and the values are for an average adult.
    var personalReference = true
    var isBeta = false
    @Binding var hasAIConsent: Bool
    let analyze: (Data, String?) async throws -> MealAnalysis

    private struct MealSelection: Identifiable { let id: UUID }

    /// What Kosten och natten is worked out from.
    private struct NightInputs: Equatable {
        let meals: [Meal]
        let nights: [SleepNight]
        let pulse: [Date: Double]
        let reference: NutritionReference
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown: CGFloat = 0
    @State private var wheelSelection: NutrientKind?
    @State private var detailNutrient: NutrientKind?
    @State private var openedMeal: MealSelection?
    @State private var captureSource: MealCaptureSource?
    @State private var showsAllMeals = false
    @State private var showsConsentWithdrawal = false
    @State private var showsAllDH4 = false
    @State private var showsDH4Content = false
    @State private var span = NutritionSpan.week
    /// Worked out away from the page, when the meals or the nights change.
    @State private var mealNights: MealNights?
    /// How far today's DH4 has grown into the wheel, 0 to 1: it plays after the patient answers yes.
    @State private var dh4Fill: CGFloat = 1
    /// False while the wheel fills, so the count changes when the wedges have grown.
    @State private var dh4Counted = true
    /// True between the tap on Ja and the question folding away.
    @State private var dh4Answering = false
    @State private var dh4Task: Task<Void, Never>?

    private let now = Date.now

    private var product: SupplementProduct { supplements.product }

    var body: some View {
        let log = NutritionLog(meals: store.meals)
        VStack(alignment: .leading, spacing: 12) {
            MealCaptureCard(isBeta: isBeta) { captureSource = $0 }
            if store.loadFailed {
                loadFailedPanel
            } else if log.meals.isEmpty {
                introPanel
                dh4Panel(log)
            } else {
                todayPanel(log)
                if let mealNights { MealNightsPanel(mealNights: mealNights, now: now) }
                nutrientPanel(log)
                dh4Panel(log)
                limitsPanel(log)
                weekPanel(log)
                scorePanel(log)
                mealsPanel(log)
            }
            footnote
        }
        .onDisappear { dh4Task?.cancel() }
        .task(id: NightInputs(meals: store.meals, nights: nights, pulse: nightPulse, reference: reference)) {
            let meals = store.meals, nights = nights, pulse = nightPulse, reference = reference
            let found = await Task.detached(priority: .userInitiated) {
                MealNights.make(meals: meals, nights: nights, pulse: pulse, reference: reference, calendar: .current)
            }.value
            if !Task.isCancelled { mealNights = found }
        }
        .sensoryFeedback(.success, trigger: dh4Counted) { _, counted in counted }
        .onAppear {
            store.load()
            supplements.load()
            guard grown < 1 else { return }
            if reduceMotion { grown = 1 } else { withAnimation(.easeOut(duration: 0.9)) { grown = 1 } }
        }
        .sheet(item: $detailNutrient) { kind in
            NutrientDetailView(kind: kind, log: log, reference: reference, now: now)
        }
        .sheet(item: $openedMeal) { selection in
            MealDetailView(store: store, mealID: selection.id, reference: reference, glucose: glucose)
        }
        .sheet(isPresented: $showsDH4Content) {
            SupplementContentView(product: product, reference: reference)
        }
        .mealCapture(source: $captureSource, store: store, isBeta: isBeta, hasAIConsent: $hasAIConsent, analyze: analyze)
        .confirmationDialog("Återkalla godkännandet för AI-analys?", isPresented: $showsConsentWithdrawal,
                            titleVisibility: .visible) {
            Button("Återkalla", role: .destructive) { hasAIConsent = false }
        } message: {
            Text("Dina sparade måltider finns kvar. Nästa gång du fotograferar en måltid frågar GoHealth igen.")
        }
    }

    // MARK: Empty and failed

    private var introPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            KostSectionLabel("Så fungerar Kost")
            ForEach(Array(introSteps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.footnote.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(GoalStyle.ink, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.subheadline.weight(.semibold))
                        Text(step.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: step.symbol)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .goalPanel()
    }

    private var introSteps: [(title: String, detail: String, symbol: String)] {
        [("Fotografera måltiden", "AI uppskattar vad som finns på tallriken och näringen i varje del.", "camera.viewfinder"),
         ("Justera och spara", "Ändra portioner eller ta bort det som inte stämmer innan du sparar.", "slider.horizontal.3"),
         ("Följ veckan", "Se vitaminer och mineraler mot rekommendationerna, och veckan mot förra veckan.", "chart.bar.xaxis"),
         ("Se vad natten säger", "Efter två veckor jämförs maten med din sömn och Vp(natt), pulsen medan du sover.", "moon")]
    }

    private var loadFailedPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Måltiderna kunde inte öppnas", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold))
            Button("Försök igen") { store.load() }
                .buttonStyle(.bordered)
                .tint(GoalStyle.ink)
        }
        .goalPanel()
    }

    // MARK: Today

    private func todayPanel(_ log: NutritionLog) -> some View {
        let meals = log.meals(on: now).sorted { $0.date < $1.date }
        let totals = NutritionLog.total(meals)
        let referenceEnergy = reference.energyKcal
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Idag")
                Spacer()
                Text(now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(kostLocale)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if meals.isEmpty {
                Text("Inga måltider fotograferade idag ännu.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(kostNumber(totals[.energy]))
                        .font(.system(size: 40, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("kcal")
                        .font(.subheadline.weight(.semibold))
                    Text("av ca \(kostNumber(referenceEnergy))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: 8) {
                    MealEnergyBar(meals: meals, reference: referenceEnergy, grown: grown)
                    mealLegend(meals)
                }

                if let shares = totals.energyShares {
                    VStack(spacing: 10) {
                        MacroRangeRow(title: "Protein", color: KostPalette.protein, value: shares.protein * 100,
                                      range: 10...20, grown: grown)
                        MacroRangeRow(title: "Kolhydrater", color: KostPalette.carbohydrate,
                                      value: shares.carbohydrate * 100, range: 45...60, grown: grown)
                        MacroRangeRow(title: "Fett", color: KostPalette.fat, value: shares.fat * 100, range: 25...40,
                                      grown: grown)
                        HStack(spacing: 6) {
                            Rectangle().fill(GoalStyle.ink.opacity(0.12)).frame(width: 14, height: 8)
                            Text("Rekommenderad andel av energin")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .accessibilityHidden(true)
                    }
                }

                HStack(spacing: 8) {
                    todayStat("Protein", value: totals[.protein], unit: "g", goal: reference.goal(.protein).amount,
                              color: KostPalette.protein)
                    todayStat("Kostfiber", value: totals[.fiber], unit: "g", goal: reference.goal(.fiber).amount,
                              color: KostPalette.good)
                    todayStat("Frukt & grönt", value: meals.reduce(0) { $0 + $1.produceGrams }, unit: "g",
                              goal: NutritionReference.produceGrams, color: KostPalette.plate(.vegetables))
                }
            }
        }
        .goalPanel()
    }

    /// Wraps onto more rows when the day has many meals, so no name is cut short.
    private func mealLegend(_ meals: [Meal]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10, alignment: .leading)], alignment: .leading,
                  spacing: 4) {
            ForEach(meals) { meal in
                HStack(spacing: 4) {
                    Circle().fill(KostPalette.occasion(meal.occasion)).frame(width: 7, height: 7)
                    Text("\(meal.occasion.title) \(kostNumber(meal.totals[.energy]))")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func todayStat(_ title: String, value: Double, unit: String, goal: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(kostNumber(value))
                    .font(.headline)
                    .monospacedDigit()
                Text("/ \(kostNumber(goal)) \(unit)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(KostPalette.track)
                    Capsule().fill(color).frame(width: geometry.size.width * CGFloat(min(value / goal, 1)) * grown)
                }
            }
            .frame(height: 4)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(kostNumber(value)) av \(kostNumber(goal)) \(unit)")
    }

    // MARK: Vitamins and minerals

    /// The average day over the last seven days with meals, or today.
    private func spanAmounts(_ log: NutritionLog) -> NutrientAmounts {
        switch span {
        case .today: NutritionLog.total(log.meals(on: now))
        case .week: log.averageDay(in: log.lastSevenDays(now: now)) ?? .zero
        }
    }

    private func spanPicker() -> some View {
        HStack(spacing: 0) {
            ForEach(NutritionSpan.allCases, id: \.self) { choice in
                let selected = choice == span
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { span = choice }
                } label: {
                    Text(choice == .week ? "Snitt 7 dagar" : choice.rawValue)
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

    /// The wheel's wedges: the food, and on top what DH4 brings, `share` tablets a day.
    private func wheelEntries(_ amounts: NutrientAmounts, dh4 share: Double) -> [NutrientWheelEntry] {
        NutrientKind.essentials.map { kind in
            let goal = reference.goal(kind)
            return NutrientWheelEntry(kind: kind, ratio: goal.ratio(amounts[kind]),
                                      boost: goal.ratio(product.amounts[kind]) * share)
        }
    }

    /// DH4 as it was taken: today one tablet or none; over seven days the share of the days with meals that had one,
    /// since the food is averaged over those days.
    private func dh4Share(_ log: NutritionLog) -> Double {
        switch span {
        case .today:
            return supplements.taken(on: now) ? 1 : 0
        case .week:
            let days = Set(log.meals(in: log.lastSevenDays(now: now)).map { log.calendar.startOfDay(for: $0.date) })
            guard !days.isEmpty else { return 0 }
            return Double(days.filter { supplements.taken(on: $0) }.count) / Double(days.count)
        }
    }

    private func nutrientPanel(_ log: NutritionLog) -> some View {
        let amounts = spanAmounts(log)
        let share = dh4Share(log)
        let entries = wheelEntries(amounts, dh4: share)
        let foodReached = entries.filter { $0.ratio >= 1 }.count
        // Until the wedges have grown, the count stays at the food's.
        let reached = dh4Counted ? entries.filter { $0.total >= 1 }.count : foodReached
        let lowest = entries.filter { (dh4Counted ? $0.total : $0.ratio) < 1 }
            .sorted { (dh4Counted ? $0.total : $0.ratio) < (dh4Counted ? $1.total : $1.ratio) }.prefix(3)

        return VStack(alignment: .leading, spacing: 14) {
            KostSectionLabel("Vitaminer och mineraler")
            spanPicker()
            if showsDH4Question {
                dh4Question
                    .transition(.asymmetric(insertion: .opacity,
                                            removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))))
            }

            NutrientWheel(entries: entries, selection: $wheelSelection, grown: grown, boostShown: dh4Fill) {
                wheelCenter(entries: entries, reached: reached, foodReached: foodReached, amounts: amounts)
            }
            .frame(maxWidth: 340)
            .frame(maxWidth: .infinity)

            wheelLegend(dh4: share)

            if !lowest.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Längst ifrån rekommendationen")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(Array(lowest)) { entry in
                            Button { detailNutrient = entry.kind } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.kind.title)
                                        .font(.footnote.weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                    let shown = dh4Counted ? entry.total : entry.ratio
                                    Text("\(Int((shown * 100).rounded())) %")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(KostPalette.status(shown))
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .goalPanel()
    }

    @ViewBuilder
    private func wheelCenter(entries: [NutrientWheelEntry], reached: Int, foodReached: Int,
                             amounts: NutrientAmounts) -> some View {
        if let selected = wheelSelection, let entry = entries.first(where: { $0.kind == selected }) {
            let intake = amounts[selected] + entry.boost * reference.goal(selected).amount
            Button { detailNutrient = selected } label: {
                VStack(spacing: 1) {
                    Text(selected.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("\(Int((entry.total * 100).rounded())) %")
                        .font(.system(size: 26, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(KostPalette.status(entry.total))
                    Text("\(selected.format(intake)) av \(selected.format(reference.goal(selected).amount)) \(selected.unit)")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if entry.boost > 0 {
                        Text("DH4 +\(Int((entry.boost * 100).rounded())) %")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(KostPalette.dh4)
                    }
                    Text("Visa mer")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(GoalStyle.ink)
                        .padding(.top, 2)
                }
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 0) {
                Text("\(reached)/\(entries.count)")
                    .font(.system(size: 28, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("når målet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if reached > foodReached {
                    Text("+\(reached - foodReached) från \(product.name)")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(KostPalette.dh4)
                        .padding(.top, 2)
                }
            }
        }
    }

    // MARK: Today's DH4

    /// Asked every day until the answer is yes; a yes is for the whole day.
    private var showsDH4Question: Bool { dh4Answering || !supplements.taken(on: now) }

    private var dh4Question: some View {
        HStack(spacing: 12) {
            Image(systemName: "pills.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(KostPalette.dh4, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Har du tagit din \(product.name) idag?")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(dh4Answering ? "Registrerad för idag." : "Svara ja så ser du hur den fyller på.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 6)
            Button(action: takeDH4) {
                // Same width answered or not, so the question never shifts or gets cut off.
                ZStack {
                    if dh4Answering {
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.bold))
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Text("Ja")
                            .font(.subheadline.weight(.semibold))
                            .transition(.opacity)
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 58, height: 36)
                .background(KostPalette.dh4, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(dh4Answering)
            .accessibilityLabel("Ja, jag har tagit \(product.name) idag")
        }
        .padding(10)
        .background(KostPalette.dh4.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(KostPalette.dh4.opacity(0.22))
        }
    }

    /**
     Yes for the day: the button confirms, the question folds away, the wheel shows today's food for a moment, then
     DH4 grows into it and the count follows.
     */
    private func takeDH4() {
        dh4Task?.cancel()
        // The tablet counts from now, but its part of the wheel starts empty and the question stays a moment.
        dh4Fill = 0
        dh4Counted = false
        dh4Answering = true
        supplements.record(true)
        guard !reduceMotion else {
            dh4Answering = false
            span = .today
            dh4Fill = 1
            dh4Counted = true
            return
        }
        dh4Task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.spring(duration: 0.5, bounce: 0.1)) {
                dh4Answering = false
                span = .today
            }
            try? await Task.sleep(for: .milliseconds(1_000))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 1.6, bounce: 0.12)) { dh4Fill = 1 }
            try? await Task.sleep(for: .milliseconds(1_100))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.5)) { dh4Counted = true }
        }
    }

    private func wheelLegend(dh4 share: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                legendItem(KostPalette.good, "100 %+")
                legendItem(KostPalette.fair, "75–99")
                legendItem(KostPalette.low, "50–74")
                legendItem(KostPalette.poor, "< 50")
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Circle()
                        .strokeBorder(GoalStyle.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                        .frame(width: 10, height: 10)
                    Text("NNR 2023")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            if share > 0 {
                legendItem(KostPalette.dh4, span == .today ? "Från din \(product.name) idag" : "Från \(product.name) de dagar du tog den")
                    .transition(.opacity)
            }
        }
        .accessibilityHidden(true)
    }

    private func legendItem(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    // MARK: DH4

    /// What the tablet adds: the wheel's count without and with it, every nutrient it lifts, the last week's tablets
    /// and a check against the upper levels.
    private func dh4Panel(_ log: NutritionLog) -> some View {
        let amounts = spanAmounts(log)
        let entries = wheelEntries(amounts, dh4: 1).filter { $0.boost > 0 }
        let without = wheelEntries(amounts, dh4: 0).filter { $0.ratio >= 1 }.count
        let with = wheelEntries(amounts, dh4: 1).filter { $0.total >= 1 }.count
        // The gaps the tablet fills come first.
        let ordered = entries.sorted { ($0.ratio < 1 ? 0 : 1, $0.ratio) < ($1.ratio < 1 ? 0 : 1, $1.ratio) }
        let shown = showsAllDH4 ? ordered : Array(ordered.prefix(6))
        let over = product.overUpperLevel(food: amounts)
        let days = supplements.lastDays(7, now: now)
        let taken = days.filter { $0.taken == true }.count
        let hasFood = !log.meals.isEmpty

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Vad \(product.name) tillför")
                Spacer()
                Button { showsDH4Content = true } label: {
                    Label("Innehåll", systemImage: "info.circle")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(KostPalette.dh4)
            }

            if hasFood {
                HStack(spacing: 10) {
                    dh4Count("Maten", value: without, total: NutrientKind.essentials.count, highlighted: false)
                    Image(systemName: "arrow.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                    dh4Count("Maten + \(product.name)", value: with, total: NutrientKind.essentials.count, highlighted: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Maten når \(without) av \(NutrientKind.essentials.count) näringsämnen målet, maten och en \(product.name) \(with)")

                VStack(spacing: 10) {
                    HStack {
                        Text(span == .today ? "Idag" : "Snitt per dag, 7 dagar")
                        Spacer()
                        legendItem(KostPalette.dh4, "Från \(product.name)")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    ForEach(shown) { entry in
                        Button { detailNutrient = entry.kind } label: {
                            DH4Row(entry: entry, grown: grown)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if ordered.count > 6 {
                        Button(showsAllDH4 ? "Visa färre" : "Visa alla \(ordered.count)") {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { showsAllDH4.toggle() }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(GoalStyle.ink)
                        .frame(maxWidth: .infinity)
                    }
                }
            } else {
                if showsDH4Question { dh4Question }
                Text("En tablett ger \(product.nutrients.count) vitaminer och mineraler. Fotografera dina måltider så ser du vad den fyller på.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    ForEach(days, id: \.day) { day in
                        VStack(spacing: 3) {
                            Circle()
                                .fill(day.taken == true ? KostPalette.dh4 : Color.clear)
                                .overlay { Circle().strokeBorder(day.taken == true ? .clear : Color.black.opacity(0.15), lineWidth: 1.5) }
                                .frame(width: 14, height: 14)
                            Text(day.day.formatted(.dateTime.weekday(.narrow).locale(kostLocale)))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Tagen \(taken) av 7 dagar")
                        .font(.footnote.weight(.semibold))
                    Text(taken >= 6 ? "Bra regelbundenhet" : "Jämnast effekt om du tar den varje dag")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(product.name) tagen \(taken) av de senaste 7 dagarna")

            if hasFood {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: over.isEmpty ? "checkmark.shield" : "exclamationmark.triangle")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(over.isEmpty ? KostPalette.good : KostPalette.low)
                    Text(over.isEmpty
                         ? "Med maten och \(product.name) är du under de övre gränserna för säkert intag."
                         : "\(over.map(\.title).joined(separator: ", ")) går över den övre gränsen för säkert intag med maten och \(product.name). Prata med din läkare.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if product.isPreliminary {
                Text("Innehållet i \(product.name) är preliminärt.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .goalPanel()
    }

    private func dh4Count(_ title: String, value: Int, total: Int, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(highlighted ? KostPalette.dh4 : .secondary)
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text("\(value)")
                    .font(.system(size: 30, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("/\(total)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("når målet")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlighted ? KostPalette.dh4.opacity(0.08) : GoalStyle.page,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: Limits

    private func limitsPanel(_ log: NutritionLog) -> some View {
        let amounts = spanAmounts(log)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Begränsa")
                Spacer()
                Text(span == .today ? "Idag" : "Snitt per dag, 7 dagar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(NutrientKind.limits) { kind in
                Button { detailNutrient = kind } label: {
                    LimitBar(kind: kind, intake: amounts[kind], limit: reference.goal(kind).amount, grown: grown)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .goalPanel()
    }

    // MARK: The week

    private struct Comparison: Identifiable {
        let title: String
        let last: Double?
        let this: Double?
        /// True for a ceiling, where less is better; nil where neither way is better, as for energy.
        let lessIsBetter: Bool?
        var id: String { title }
    }

    private func comparisons(_ log: NutritionLog) -> [Comparison] {
        let thisWeek = log.thisWeek(now: now), lastWeek = log.lastWeek(now: now)
        let this = log.averageDay(in: thisWeek), last = log.averageDay(in: lastWeek)
        func ratio(_ kind: NutrientKind, _ amounts: NutrientAmounts?) -> Double? {
            amounts.map { reference.goal(kind).ratio($0[kind]) }
        }
        var rows: [Comparison] = [.init(title: "Energi", last: ratio(.energy, last), this: ratio(.energy, this), lessIsBetter: nil)]
        for kind in [NutrientKind.protein, .fiber] {
            rows.append(.init(title: kind.title, last: ratio(kind, last), this: ratio(kind, this), lessIsBetter: false))
        }
        rows.append(.init(title: "Frukt & grönt",
                          last: log.averageProduce(in: lastWeek).map { $0 / NutritionReference.produceGrams },
                          this: log.averageProduce(in: thisWeek).map { $0 / NutritionReference.produceGrams },
                          lessIsBetter: false))
        for kind in [NutrientKind.vitaminD, .calcium, .iron, .folate, .iodine] {
            rows.append(.init(title: kind.title, last: ratio(kind, last), this: ratio(kind, this), lessIsBetter: false))
        }
        for kind in NutrientKind.limits {
            rows.append(.init(title: kind.title, last: ratio(kind, last), this: ratio(kind, this), lessIsBetter: true))
        }
        return rows
    }

    private func weekPanel(_ log: NutritionLog) -> some View {
        let thisWeek = log.thisWeek(now: now), lastWeek = log.lastWeek(now: now)
        let thisDays = log.weekDays(startingAt: thisWeek.start), lastDays = log.weekDays(startingAt: lastWeek.start)
        let rows = comparisons(log)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Veckan mot förra veckan")
                Spacer()
                Text("Snitt per dag")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            weekLegend

            Chart {
                ForEach(0..<7, id: \.self) { index in
                    let weekday = thisDays[index].day.formatted(.dateTime.weekday(.abbreviated).locale(kostLocale))
                    BarMark(x: .value("Dag", weekday), y: .value("kcal", (lastDays[index].totals?[.energy] ?? 0) * grown),
                            width: .ratio(0.8))
                        .foregroundStyle(by: .value("Vecka", "Förra veckan"))
                        .position(by: .value("Vecka", "Förra veckan"))
                        .cornerRadius(2)
                    BarMark(x: .value("Dag", weekday), y: .value("kcal", (thisDays[index].totals?[.energy] ?? 0) * grown),
                            width: .ratio(0.8))
                        .foregroundStyle(by: .value("Vecka", "Denna vecka"))
                        .position(by: .value("Vecka", "Denna vecka"))
                        .cornerRadius(2)
                }
                RuleMark(y: .value("Referens", reference.energyKcal))
                    .foregroundStyle(GoalStyle.ink.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .chartForegroundStyleScale(["Förra veckan": Color.black.opacity(0.14), "Denna vecka": GoalStyle.ink])
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks { _ in AxisValueLabel() }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(GoalStyle.hairline)
                    AxisValueLabel()
                }
            }
            .frame(height: 150)
            .accessibilityLabel("Energi per dag, denna vecka mot förra veckan")

            VStack(spacing: 10) {
                HStack(alignment: .bottom, spacing: 10) {
                    Text("Andel av rekommendationen")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(width: 92, alignment: .leading)
                    GeometryReader { geometry in
                        Text("100 %")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .position(x: geometry.size.width / 1.5, y: 6)
                    }
                    .frame(height: 12)
                    Spacer().frame(width: 52)
                }
                .accessibilityHidden(true)
                ForEach(rows) { row in
                    comparisonRow(row)
                }
            }
        }
        .goalPanel()
    }

    private var weekLegend: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.18)).frame(width: 10, height: 10)
                Text("Förra veckan").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(GoalStyle.ink).frame(width: 10, height: 10)
                Text("Denna vecka").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .accessibilityHidden(true)
    }

    /// Last week's dot and this week's on a scale to one and a half times the goal, with the change at the end.
    private func comparisonRow(_ row: Comparison) -> some View {
        let ceiling = 1.5
        let change: Double? = {
            guard let this = row.this, let last = row.last, last > 0 else { return nil }
            return (this - last) / last
        }()
        let better: Bool? = {
            guard let change, let lessIsBetter = row.lessIsBetter, abs(change) >= 0.03 else { return nil }
            return lessIsBetter ? change < 0 : change > 0
        }()
        // Energy has no better direction, so its dot stays ink.
        let thisColor = row.this.map { ratio in
            row.lessIsBetter == nil ? GoalStyle.ink : KostPalette.status(ratio, limit: row.lessIsBetter == true)
        } ?? .clear
        return HStack(spacing: 10) {
            Text(row.title)
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 92, alignment: .leading)
            GeometryReader { geometry in
                let width = geometry.size.width
                let x: (Double) -> CGFloat = { width * CGFloat(min($0, ceiling) / ceiling) }
                ZStack(alignment: .leading) {
                    Capsule().fill(KostPalette.track).frame(height: 3)
                    Rectangle()
                        .fill(GoalStyle.ink.opacity(0.45))
                        .frame(width: 1, height: 14)
                        .offset(x: width / CGFloat(ceiling))
                    if let last = row.last, let this = row.this {
                        Capsule()
                            .fill(thisColor.opacity(0.35))
                            .frame(width: abs(x(this) - x(last)) * grown, height: 3)
                            .offset(x: min(x(this), x(last)))
                    }
                    if let last = row.last {
                        Circle().fill(Color.black.opacity(0.22)).frame(width: 9, height: 9).offset(x: x(last) - 4.5)
                    }
                    if let this = row.this {
                        Circle()
                            .fill(thisColor)
                            .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                            .frame(width: 12, height: 12)
                            .offset(x: x(this * Double(grown)) - 6)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 16)
            Text(change.map { "\($0 >= 0 ? "+" : "−")\(Int((abs($0) * 100).rounded())) %" } ?? "–")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(better.map { $0 ? KostPalette.good : KostPalette.poor } ?? Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 52, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(comparisonLabel(row, change: change))
    }

    private func comparisonLabel(_ row: Comparison, change: Double?) -> String {
        let percent: (Double?) -> String = { $0.map { "\(Int(($0 * 100).rounded())) procent" } ?? "inga måltider" }
        var label = "\(row.title): denna vecka \(percent(row.this)) av rekommendationen, förra veckan \(percent(row.last))"
        if let change { label += ", förändring \(Int((change * 100).rounded())) procent" }
        return label
    }

    // MARK: The diet score

    private func scorePanel(_ log: NutritionLog) -> some View {
        let week = log.lastSevenDays(now: now)
        let earlier = DateInterval(start: week.start.addingTimeInterval(-7 * 86_400), end: week.start)
        let score = NutritionScore.make(log.meals(in: week), reference: reference)
        let previous = NutritionScore.make(log.meals(in: earlier), reference: reference)
        let snapshot = NutritionGradeSnapshot.make(log, reference: reference, now: now)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Kostbetyg")
                Spacer()
                Text("Senaste 7 dagarna")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let score {
                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    HStack(alignment: .lastTextBaseline, spacing: 2) {
                        Text("\(score.total)")
                            .font(.system(size: 44, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("/100")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(score.rating)
                            .font(.subheadline.weight(.semibold))
                        if let previous {
                            let delta = score.total - previous.total
                            Text(delta == 0 ? "Samma som veckan innan" : "\(delta > 0 ? "+" : "−")\(abs(delta)) mot veckan innan")
                                .font(.caption)
                                .foregroundStyle(delta > 0 ? KostPalette.good : delta < 0 ? KostPalette.poor : .secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if let trend = snapshot?.trend, trend.count >= 2 {
                        scoreTrend(trend)
                    }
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
                        .accessibilityLabel("\(factor.title): \(factor.value), \(Int((factor.share * 100).rounded())) procent")
                    }
                }
                if let weakest = score.weakest {
                    Button { detailNutrient = weakest } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(KostPalette.low)
                            Text("Lägst i förhållande till energin: \(weakest.title.lowercased())")
                                .font(.footnote)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(10)
                        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Text("Betyget jämför näringen per kalori med de nordiska näringsrekommendationerna, så en måltid du inte fotograferat sänker det inte. Det ingår i ditt Hälsobetyg.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Fotografera minst två måltider för att få ett kostbetyg.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }

    private func scoreTrend(_ trend: [Double]) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(trend.enumerated()), id: \.offset) { index, value in
                RoundedRectangle(cornerRadius: 1)
                    .fill(index == trend.count - 1 ? GoalStyle.ink : Color.black.opacity(0.16))
                    .frame(width: 4, height: max(3, 34 * CGFloat(value / 100) * grown))
            }
        }
        .frame(height: 34, alignment: .bottom)
        .accessibilityHidden(true)
    }

    // MARK: Meals

    private func mealsPanel(_ log: NutritionLog) -> some View {
        let days = log.days()
        let shown = showsAllMeals ? days : Array(days.prefix(3))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Måltider")
                Spacer()
                Text("\(log.meals.count) sparade")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(shown, id: \.day) { day in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(dayTitle(day.day))
                            .font(.footnote.weight(.semibold))
                        Spacer()
                        Text("\(kostNumber(NutritionLog.total(day.meals)[.energy])) kcal")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ForEach(day.meals.reversed()) { meal in
                        Button { openedMeal = MealSelection(id: meal.id) } label: {
                            MealRow(meal: meal, photo: store.photo(for: meal))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if day.day != shown.last?.day { Divider() }
            }
            if days.count > 3 {
                Button(showsAllMeals ? "Visa färre" : "Visa alla \(days.count) dagar") {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { showsAllMeals.toggle() }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(GoalStyle.ink)
                .frame(maxWidth: .infinity)
            }
        }
        .goalPanel()
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Idag" }
        if calendar.isDateInYesterday(day) { return "Igår" }
        let text = day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(kostLocale))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: Footnote

    private var footnote: some View {
        VStack(spacing: 8) {
            Text(personalReference
                 ? "Referensvärden från de nordiska näringsrekommendationerna (NNR 2023) för din ålder och ditt kön, vid måttlig aktivitet."
                 : "Referensvärden från NNR 2023 för en genomsnittlig vuxen. Ange ålder och kön i hälsoprofilen för personliga värden.")
            Text("Uppskattningarna är ungefärliga och ersätter inte råd från vården. Övre gränser för säkert intag från EFSA.")
            if hasAIConsent && !isBeta {
                Button("Återkalla godkännandet för AI-analys") { showsConsentWithdrawal = true }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(GoalStyle.ink)
            }
            if isBeta {
                Text("Testdata")
            }
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

/// A saved meal in the list: the photo, the title, the time and the energy, with the split between the macronutrients.
struct MealRow: View {
    let meal: Meal
    let photo: Data?

    var body: some View {
        HStack(spacing: 12) {
            MealThumbnail(meal: meal, photo: photo, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(meal.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(meal.date.formatted(.dateTime.hour().minute().locale(kostLocale)))
                    Text("·")
                    Text(meal.occasion.title)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                MacroSplitBar(amounts: meal.totals)
                    .frame(maxWidth: 140)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(kostNumber(meal.totals[.energy]))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text("kcal")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(meal.title), \(meal.occasion.title) \(meal.date.formatted(.dateTime.hour().minute().locale(kostLocale))), \(kostNumber(meal.totals[.energy])) kilokalorier")
        .accessibilityAddTraits(.isButton)
    }
}

/// The meal's photo, or its meal's symbol on the meal's colour when there is none.
struct MealThumbnail: View {
    let meal: Meal
    let photo: Data?
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: meal.occasion.symbol)
                    .font(.system(size: size * 0.36, weight: .regular))
                    .foregroundStyle(KostPalette.occasion(meal.occasion))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(KostPalette.occasion(meal.occasion).opacity(0.12))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// One nutrient in "Vad DH4 tillför": the food's part of the goal, DH4's on top, and the two shares.
struct DH4Row: View {
    let entry: NutrientWheelEntry
    var grown: CGFloat = 1

    private let ceiling = 2.0

    var body: some View {
        HStack(spacing: 10) {
            Text(entry.kind.title)
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 96, alignment: .leading)
            GeometryReader { geometry in
                let width = geometry.size.width
                let x: (Double) -> CGFloat = { width * CGFloat(min($0, ceiling) / ceiling) }
                ZStack(alignment: .leading) {
                    Capsule().fill(KostPalette.track)
                    HStack(spacing: 0) {
                        Rectangle().fill(KostPalette.status(entry.ratio)).frame(width: x(entry.ratio) * grown)
                        Rectangle().fill(KostPalette.dh4.opacity(0.9))
                            .frame(width: max(0, x(entry.total) - x(entry.ratio)) * grown)
                    }
                    .clipShape(Capsule())
                    Rectangle()
                        .fill(GoalStyle.ink.opacity(0.55))
                        .frame(width: 1, height: 12)
                        .offset(x: x(1))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 8)
            HStack(spacing: 3) {
                Text("\(Int((entry.ratio * 100).rounded()))")
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.tertiary)
                Text("\(Int((entry.total * 100).rounded())) %")
                    .fontWeight(.semibold)
                    .foregroundStyle(entry.total >= 1 ? KostPalette.good : GoalStyle.ink)
            }
            .font(.caption)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: 76, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.kind.title): \(Int((entry.ratio * 100).rounded())) procent av rekommendationen från maten, \(Int((entry.total * 100).rounded())) procent med DH4")
    }
}

/// The tablet's content, nutrient by nutrient, and how much of the patient's recommended intake each covers.
struct SupplementContentView: View {
    let product: SupplementProduct
    let reference: NutritionReference

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(product.nutrients) { kind in
                        let goal = reference.goal(kind)
                        HStack {
                            Text(kind.title)
                            Spacer()
                            Text("\(kind.format(product.amounts[kind])) \(kind.unit)")
                                .monospacedDigit()
                            Text("\(Int((goal.ratio(product.amounts[kind]) * 100).rounded())) %")
                                .font(.footnote.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(KostPalette.dh4)
                                .frame(width: 52, alignment: .trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text("Per \(product.dose)")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Procenten är andelen av ditt rekommenderade dagliga intag enligt NNR 2023.")
                        if product.isPreliminary {
                            Text("Innehållet är preliminärt och uppdateras när produktbladet är klart.")
                        }
                    }
                }
            }
            .navigationTitle(product.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The period the vitamins and minerals are shown for.
enum NutritionSpan: String, CaseIterable {
    case today = "Idag"
    case week = "7 dagar"
}
