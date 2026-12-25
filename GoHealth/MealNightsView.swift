import SwiftUI

/// Kosten och natten in Kost: last night beside what was eaten before it, the patterns that hold so far, and the way to
/// all of it.
struct MealNightsPanel: View {
    let mealNights: MealNights
    let now: Date

    /// Last night, when a meal was photographed the day before it.
    private var lastNight: MealNight? {
        mealNights.nights.first.flatMap { Calendar.current.isDate($0.wakeDay, inSameDayAs: now) ? $0 : nil }
    }

    var body: some View {
        NavigationLink {
            MealNightsView(mealNights: mealNights)
                .toolbar(.visible, for: .navigationBar)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    KostSectionLabel("Kosten och natten")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                if let lastNight { MealNightRow(night: lastNight, title: "I natt") }
                let found = mealNights.found
                if !found.isEmpty {
                    if lastNight != nil { Divider() }
                    ForEach(found.prefix(2)) { DietPatternRow(pattern: $0) }
                    if found.count > 2 {
                        Text("\(found.count - 2) till")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if mealNights.isEnough {
                    Text("Inget tydligt mönster mellan maten och nätterna än, efter \(mealNights.whole) nätter.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    MealNightsProgress(count: mealNights.whole)
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(GoalStyle.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .goalPanel()
    }
}

/// How many nights there are to compare, until there are enough.
private struct MealNightsProgress: View {
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Söker samband")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(count) av \(MealNights.leastNights) nätter")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(KostPalette.track)
                    Capsule().fill(KostPalette.good)
                        .frame(width: geometry.size.width * min(CGFloat(count) / CGFloat(MealNights.leastNights), 1))
                }
            }
            .frame(height: 5)
            Text("Fotografera minst två måltider om dagen och sov med klockan på, så jämförs maten med sömnen och nattpulsen.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One night: how long it was slept and Nattpuls, each against the person's own normal, and what stood out in the food.
private struct MealNightRow: View {
    let night: MealNight
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                tile(.sleep, color: BalancePalette.sleep)
                tile(.pulse, color: BalancePalette.pulse(.night))
            }
            let factors = DietFactor.allCases.filter { night.factors.contains($0) }
            Text(factors.isEmpty ? "Inget som brukar störa natten i maten dagen före."
                                 : "Dagen före: " + factors.map { $0.title.lowercased() }.joined(separator: ", ") + ".")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func tile(_ outcome: NightOutcome, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(outcome.title).font(.caption).foregroundStyle(.secondary)
            }
            Text(night.value(outcome).map(outcome.format) ?? "Ingen mätning")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let value = night.value(outcome), let usual = night.usual(outcome) {
                Text("\(outcome.change(value - usual)) mot ditt normala")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// One pattern in a line: what in the food, what it goes with, and how sure it is.
private struct DietPatternRow: View {
    let pattern: DietPattern

    var body: some View {
        let difference = pattern.difference ?? 0
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: pattern.factor.symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 34, height: 34)
                .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(pattern.factor.title).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 6)
                    Text("\(pattern.outcome.title) \(pattern.outcome.change(difference))")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(pattern.outcome.isWorse(difference) ? KostPalette.poor : KostPalette.good)
                }
                Text(pattern.strength == .clear ? "Tydligt mönster" : "Möjligt mönster")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Every comparison between the food and the nights, each night, and how it is made.
struct MealNightsView: View {
    let mealNights: MealNights

    var body: some View {
        let found = mealNights.found
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 14) {
                    KostSectionLabel("Mönster hos dig")
                    if !mealNights.isEnough {
                        MealNightsProgress(count: mealNights.whole)
                    } else if found.isEmpty {
                        Text("Inget tydligt mönster än, efter \(mealNights.whole) nätter. Det är också ett svar: inget i maten har hittills hängt ihop med dina nätter.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(found) { pattern in
                        VStack(alignment: .leading, spacing: 6) {
                            DietPatternRow(pattern: pattern)
                            if let text = pattern.text {
                                Text(text)
                                    .font(.footnote)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text("\(pattern.with.count) nätter med, \(pattern.without.count) utan")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if pattern.id != found.last?.id { Divider() }
                    }
                    if !found.isEmpty {
                        Text("De kan hänga ihop, men det är inte säkert att maten är orsaken. Helger, stress och träning kan ligga bakom båda.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .goalPanel()
                comparisons
                nights
                about
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle("Kosten och natten")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var comparisons: some View {
        VStack(alignment: .leading, spacing: 12) {
            KostSectionLabel("Det som jämförs")
            ForEach(DietFactor.allCases) { factor in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Label {
                            Text(factor.title)
                        } icon: {
                            Image(systemName: factor.symbol).frame(width: 22)
                        }
                        .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 6)
                        Text(state(factor))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(factor.rule)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(NightOutcome.allCases) { outcome in
                        if let pattern = mealNights.pattern(factor, outcome), pattern.strength != .waiting,
                           let with = pattern.meanWith, let without = pattern.meanWithout {
                            HStack {
                                Text(outcome.title)
                                Spacer()
                                Text("med \(outcome.format(with)) · utan \(outcome.format(without))")
                                    .monospacedDigit()
                            }
                            .font(.caption)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                if factor != DietFactor.allCases.last { Divider() }
            }
        }
        .goalPanel()
    }

    /// "Tydligt mönster", "Inget mönster", or how many nights there are with and without it.
    private func state(_ factor: DietFactor) -> String {
        let patterns = NightOutcome.allCases.compactMap { mealNights.pattern(factor, $0) }
        switch patterns.map(\.strength).max() {
        case .clear?: return "Tydligt mönster"
        case .possible?: return "Möjligt mönster"
        case DietPattern.Strength.none?: return "Inget mönster"
        default:
            let nights = mealNights.pattern(factor, .sleep)
            return "\(nights?.with.count ?? 0) nätter med, \(nights?.without.count ?? 0) utan"
        }
    }

    @ViewBuilder
    private var nights: some View {
        let recent = Array(mealNights.nights.prefix(14))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                KostSectionLabel("Natt för natt")
                ForEach(recent) { night in
                    MealNightRow(night: night, title: SleepNights.name(wakeDay: night.wakeDay, calendar: .current).capitalizedSentence)
                    if night.id != recent.last?.id { Divider() }
                }
            }
            .goalPanel()
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 8) {
            KostSectionLabel("Så räknas det")
            Text("Varje dags fotograferade måltider, från att du vaknade till att du somnade, jämförs med natten efter. Dagar med minst två måltider och 500 kcal räknas. Det krävs \(MealNights.leastNights) sådana nätter, och minst \(MealNights.leastEach) på varje sida av jämförelsen.")
            Text("Möjligt mönster: skillnaden uppstår av en slump i högst 1 fall av 20. Tydligt mönster: den håller även när hänsyn tas till att flera saker jämförs samtidigt.")
            Text("Det som jämförs är valt efter studier där sen mat, alkohol, koffein, socker, mättat fett och lite fiber har hängt ihop med sämre sömn eller högre puls på natten.")
            Text("Allt räknas ut på din iPhone. Det är en vägledning, inte en diagnos.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .goalPanel()
    }
}

private extension String {
    var capitalizedSentence: String { prefix(1).uppercased() + dropFirst() }
}
