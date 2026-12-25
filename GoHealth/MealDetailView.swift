import Charts
import SwiftUI

// MARK: - A meal

/// A saved meal: the photo, its name and time to change, the plate model, how the blood glucose answered, how much of the
/// day's needs it brings, its foods to adjust, and a new analysis when something is wrong.
struct MealDetailView: View {
    @ObservedObject var store: MealStore
    let mealID: UUID
    let reference: NutritionReference
    /// The sensor's readings, when there are any.
    var glucose: GlucoseLog? = nil
    /// Analyses the kept photo again; nil when the patient has not agreed to send photos.
    var analyze: ((Data, String?) async throws -> MealAnalysis)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown: CGFloat = 0
    @State private var wheelSelection: NutrientKind?
    /// The name while it is written; nil when it is as saved.
    @State private var title: String?
    @FocusState private var editsTitle: Bool
    @State private var hint = ""
    @State private var analysisTask: Task<Void, Never>?
    @State private var analysisFailure: String?
    @State private var showsDeletion = false
    @State private var showsSaveError = false

    private var meal: Meal? { store.meals.first { $0.id == mealID } }

    var body: some View {
        NavigationStack {
            Group {
                if let meal {
                    content(meal)
                } else {
                    ContentUnavailableView("Måltiden finns inte längre", systemImage: "leaf")
                }
            }
            .background(GoalStyle.page.ignoresSafeArea())
            .navigationTitle("Måltid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klar") {
                        saveTitle()
                        dismiss()
                    }
                }
            }
        }
        .onChange(of: editsTitle) { _, isEditing in if !isEditing { saveTitle() } }
        .onDisappear {
            saveTitle()
            analysisTask?.cancel()
        }
        .onAppear {
            if reduceMotion { grown = 1 } else { withAnimation(.easeOut(duration: 0.8).delay(0.15)) { grown = 1 } }
        }
        .alert("Ändringen kunde inte sparas", isPresented: $showsSaveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func content(_ meal: Meal) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header(meal)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        TextField("Namn på måltiden", text: Binding { title ?? meal.title } set: { title = $0 }, axis: .vertical)
                            .font(.title3.weight(.semibold))
                            .focused($editsTitle)
                            .submitLabel(.done)
                            .onChange(of: title) { _, text in
                                // Return ends the name instead of adding a line to it.
                                guard let text, text.contains("\n") else { return }
                                title = text.replacingOccurrences(of: "\n", with: "")
                                editsTitle = false
                            }
                        Image(systemName: "pencil")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    DatePicker("Tid", selection: time(meal), in: ...max(Date.now, meal.date))
                        .font(.subheadline)
                        .environment(\.locale, kostLocale)
                    MealTotals(meal: meal)
                    Text(meal.confidence.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .goalPanel()

                if !meal.plate.isEmpty { platePanel(meal) }
                if let response = glucoseResponse(meal) { glucosePanel(meal, response) }
                nutrientPanel(meal)
                itemsPanel(meal)
                if let analyze, let photo = store.photo(for: meal) { correctionPanel(meal, photo, analyze) }

                if !meal.notes.isEmpty {
                    Label(meal.notes, systemImage: "sparkles")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }

                Button(role: .destructive) { showsDeletion = true } label: {
                    Label("Ta bort måltiden", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(KostPalette.poor)
                .confirmationDialog("Ta bort måltiden?", isPresented: $showsDeletion, titleVisibility: .visible) {
                    Button("Ta bort", role: .destructive) {
                        do {
                            try store.remove(meal)
                            dismiss()
                        } catch {
                            showsSaveError = true
                        }
                    }
                } message: {
                    Text("Måltiden och dess bild tas bort från din iPhone.")
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Changes

    private func saveTitle() {
        guard let text = title?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        title = nil
        guard var updated = meal, !text.isEmpty, text != updated.title else { return }
        updated.title = text
        persist(updated)
    }

    private func time(_ meal: Meal) -> Binding<Date> {
        Binding { self.meal?.date ?? meal.date } set: { date in
            guard var updated = self.meal else { return }
            updated.date = date
            persist(updated)
        }
    }

    /// The patient says what is wrong, and the kept photo is analysed again with it.
    private func correctionPanel(_ meal: Meal, _ photo: Data, _ analyze: @escaping (Data, String?) async throws -> MealAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KostSectionLabel("Stämmer något inte?")
            if analysisTask != nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Analyserar igen…").font(.subheadline)
                }
                .frame(minHeight: 44)
            } else {
                MealHintField(hint: $hint, prompt: "Till exempel: havredryck, inte mjölk. Eller: ett glas vin till") {
                    analyzeAgain(photo, analyze)
                }
                if let analysisFailure {
                    Text(analysisFailure)
                        .font(.footnote)
                        .foregroundStyle(KostPalette.poor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .goalPanel()
    }

    private func analyzeAgain(_ photo: Data, _ analyze: @escaping (Data, String?) async throws -> MealAnalysis) {
        saveTitle()
        analysisFailure = nil
        analysisTask = Task {
            defer { analysisTask = nil }
            do {
                let analysis = try await analyze(photo, hint.trimmingCharacters(in: .whitespacesAndNewlines))
                guard !Task.isCancelled, let current = meal else { return }
                guard analysis.isFood, !analysis.items.isEmpty else { throw MealAnalysisError.notFood(analysis.notes) }
                persist(analysis.meal(at: current.date, id: current.id, hasPhoto: current.hasPhoto))
                hint = ""
            } catch {
                guard !Task.isCancelled else { return }
                analysisFailure = MealAnalysisError(error)?.localizedDescription
            }
        }
    }

    @ViewBuilder
    private func header(_ meal: Meal) -> some View {
        if let photo = store.photo(for: meal), let image = UIImage(data: photo) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(height: 220)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    private func glucoseResponse(_ meal: Meal) -> MealGlucoseResponse? {
        guard let glucose else { return nil }
        let next = store.meals.filter { $0.date > meal.date }.map(\.date).min()
        return glucose.response(to: meal.date, nextMeal: next)
    }

    private func glucosePanel(_ meal: Meal, _ response: MealGlucoseResponse) -> some View {
        let ongoing = response.minutesBack == nil && Date.now.timeIntervalSince(meal.date) < 3 * 3600
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                KostSectionLabel("Blodsockret efter måltiden")
                Spacer()
                Text(ongoing ? "Pågår" : response.size.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ongoing ? .secondary : GlucosePalette.size(response.size))
            }
            MealResponseChart(response: response)
                .frame(height: 170)
            HStack(spacing: 8) {
                glucoseTile("Steg", "+\(glucoseNumber(response.rise))", "från \(glucoseNumber(response.baseline))")
                glucoseTile("Topp", glucoseNumber(response.peak), "efter \(Int(response.minutesToPeak)) min")
                glucoseTile("Tillbaka", response.minutesBack.map(glucoseDuration) ?? "–",
                            response.minutesBack == nil ? (ongoing ? "inte än" : "inom 3 tim") : "efter måltiden")
            }
            Text(response.spiked
                 ? "Toppen gick över 7,8 mmol/L. Fiber, protein och grönsaker först i måltiden brukar ge en jämnare kurva."
                 : "Blodsockret höll sig i det snäva området, 3,9–7,8 mmol/L.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .goalPanel()
    }

    private func glucoseTile(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func platePanel(_ meal: Meal) -> some View {
        let shares = meal.plate
        return VStack(alignment: .leading, spacing: 14) {
            KostSectionLabel("Tallriksmodellen")
            HStack(alignment: .center, spacing: 18) {
                PlateModelView(shares: shares, grown: grown)
                    .frame(width: 128, height: 128)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(FoodGroup.PlatePart.allCases, id: \.self) { part in
                        let share = shares[part] ?? 0
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2).fill(KostPalette.plate(part)).frame(width: 9, height: 9)
                                Text(part.title)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            HStack(spacing: 4) {
                                Text("\(Int((share * 100).rounded())) %")
                                    .font(.footnote.weight(.semibold))
                                    .monospacedDigit()
                                Text("mål \(Int(part.ideal * 100)) %")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            Text("Streckade linjer visar Tallriksmodellen: hälften grönsaker, en fjärdedel vardera av potatis eller spannmål och av fisk, kött, ägg eller baljväxter. Beräknat på vikt.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .goalPanel()
    }

    private func nutrientPanel(_ meal: Meal) -> some View {
        let totals = meal.totals
        let entries = NutrientKind.essentials.map { kind in
            NutrientWheelEntry(kind: kind, ratio: reference.goal(kind).ratio(totals[kind]))
        }
        return VStack(alignment: .leading, spacing: 14) {
            KostSectionLabel("Andel av dagsbehovet")
            NutrientWheel(entries: entries, selection: $wheelSelection, grown: grown) {
                if let selected = wheelSelection, let entry = entries.first(where: { $0.kind == selected }) {
                    VStack(spacing: 1) {
                        Text(selected.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("\(Int((entry.ratio * 100).rounded())) %")
                            .font(.system(size: 24, weight: .semibold))
                            .monospacedDigit()
                        Text("\(selected.format(totals[selected])) \(selected.unit)")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } else {
                    VStack(spacing: 0) {
                        Text("\(entries.filter { $0.ratio >= 0.33 }.count)")
                            .font(.system(size: 26, weight: .semibold))
                            .monospacedDigit()
                        Text("ger minst en tredjedel")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .frame(maxWidth: 300)
            .frame(maxWidth: .infinity)
            Text("Den streckade ringen är hela dagens rekommenderade intag. En måltid brukar ge en tredjedel eller mindre.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .goalPanel()
    }

    private func itemsPanel(_ meal: Meal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            KostSectionLabel("Innehåll")
            ForEach(meal.items) { item in
                MealItemEditor(item: binding(item, in: meal), canRemove: meal.items.count > 1) {
                    var updated = meal
                    updated.items.removeAll { $0.id == item.id }
                    persist(updated)
                }
                if item.id != meal.items.last?.id { Divider() }
            }
        }
        .goalPanel()
    }

    private func binding(_ item: MealItem, in meal: Meal) -> Binding<MealItem> {
        Binding {
            self.meal?.items.first { $0.id == item.id } ?? item
        } set: { updated in
            guard var current = self.meal, let index = current.items.firstIndex(where: { $0.id == item.id }) else { return }
            current.items[index] = updated
            persist(current)
        }
    }

    private func persist(_ meal: Meal) {
        do { try store.save(meal) } catch { showsSaveError = true }
    }
}

// MARK: - A nutrient

/// One nutrient over two weeks: the average day against the recommendation, each day, and the foods it came from.
struct NutrientDetailView: View {
    let kind: NutrientKind
    let log: NutritionLog
    let reference: NutritionReference
    let now: Date

    @Environment(\.dismiss) private var dismiss

    private struct DayValue: Identifiable {
        let day: Date
        let value: Double?
        var id: Date { day }
    }

    var body: some View {
        let goal = reference.goal(kind)
        let week = log.lastSevenDays(now: now)
        let average = log.averageDay(in: week)?[kind]
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    summary(goal: goal, average: average)
                    daysPanel(goal: goal)
                    sourcesPanel(log.meals(in: week))
                    VStack(alignment: .leading, spacing: 6) {
                        KostSectionLabel("Finns i")
                        Text(kind.sources)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .goalPanel()
                    Text("Rekommendationen kommer från de nordiska näringsrekommendationerna 2023 (NNR 2023), som Livsmedelsverket ger ut i Sverige. Värdena från dina måltider är uppskattningar.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                .padding(16)
            }
            .background(GoalStyle.page.ignoresSafeArea())
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klar") { dismiss() }
                }
            }
        }
    }

    private func summary(goal: NutrientGoal, average: Double?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(kind.role)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if let average {
                let ratio = goal.ratio(average)
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(kind.format(average))
                        .font(.system(size: 38, weight: .semibold))
                        .monospacedDigit()
                    Text(kind.unit)
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    Text("\(Int((ratio * 100).rounded())) %")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(KostPalette.status(ratio, limit: goal.isLimit))
                }
                Text("Per dag i snitt de senaste 7 dagarna, mot rekommendationen \(goal.label(kind)) per dag.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Inga måltider de senaste 7 dagarna.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }

    private func daysPanel(goal: NutrientGoal) -> some View {
        let calendar = log.calendar
        let today = calendar.startOfDay(for: now)
        let days = (0..<14).reversed().compactMap { back -> DayValue? in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let meals = log.meals(on: day)
            return DayValue(day: day, value: meals.isEmpty ? nil : NutritionLog.total(meals)[kind])
        }
        let highest = days.compactMap(\.value).max() ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            KostSectionLabel("Senaste två veckorna")
            Chart {
                ForEach(days) { day in
                    if let value = day.value {
                        BarMark(x: .value("Dag", day.day, unit: .day), y: .value(kind.unit, value), width: .ratio(0.6))
                            .foregroundStyle(KostPalette.status(goal.ratio(value), limit: goal.isLimit))
                            .cornerRadius(2)
                    }
                }
                RuleMark(y: .value("Rekommendation", goal.amount))
                    .foregroundStyle(GoalStyle.ink.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text(goal.label(kind))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.day(), centered: true)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(GoalStyle.hairline)
                    AxisValueLabel()
                }
            }
            .chartYScale(domain: 0...max(goal.amount * 1.3, highest * 1.1))
            .environment(\.locale, kostLocale)
            .frame(height: 170)
            .accessibilityLabel("\(kind.title) per dag de senaste två veckorna")
        }
        .goalPanel()
    }

    private func sourcesPanel(_ meals: [Meal]) -> some View {
        var byFood: [String: (name: String, amount: Double)] = [:]
        for item in meals.flatMap(\.items) {
            let key = item.name.lowercased()
            byFood[key, default: (item.name, 0)].amount += item.eaten[kind]
        }
        let total = byFood.values.reduce(0) { $0 + $1.amount }
        let top = byFood.values.filter { $0.amount > 0 }.sorted { $0.amount > $1.amount }.prefix(5)
        return VStack(alignment: .leading, spacing: 12) {
            KostSectionLabel("Mest från")
            if top.isEmpty || total <= 0 {
                Text("Inget av dina livsmedel de senaste 7 dagarna gav \(kind.title.lowercased()).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(top), id: \.name) { food in
                    let share = food.amount / total
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(food.name)
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text("\(Int((share * 100).rounded())) %")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(KostPalette.track)
                                Capsule().fill(GoalStyle.ink.opacity(0.75)).frame(width: geometry.size.width * CGFloat(share))
                            }
                        }
                        .frame(height: 5)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(food.name): \(Int((share * 100).rounded())) procent")
                }
                Text("Andel av \(kind.title.lowercased()) från dina måltider de senaste 7 dagarna.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
    }
}
