import SwiftUI

/**
 Intag: what goes in and what it does. At the top, every day, the question whether DH4 is taken; under it Kost, the
 photographed meals and their nutrients, and Blodsocker, the sensor on the left shoulder.
 */
struct IntakeDashboard: View {
    enum Segment: String, CaseIterable {
        case nutrition = "Kost"
        case glucose = "Blodsocker"

        var symbol: String {
            switch self {
            case .nutrition: "carrot"
            case .glucose: "drop"
            }
        }
    }

    @ObservedObject var meals: MealStore
    @ObservedObject var supplements: SupplementStore
    @ObservedObject var glucose: GlucoseStore
    let reference: NutritionReference
    var personalReference = true
    var isBeta = false
    @Binding var hasAIConsent: Bool
    let analyze: (Data, String?) async throws -> MealAnalysis

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage("intakeSegment") private var segment = Segment.nutrition
    @State private var withDH4: Bool

    init(meals: MealStore, supplements: SupplementStore, glucose: GlucoseStore, reference: NutritionReference,
         personalReference: Bool = true, isBeta: Bool = false, hasAIConsent: Binding<Bool>,
         analyze: @escaping (Data, String?) async throws -> MealAnalysis) {
        self.meals = meals
        self.supplements = supplements
        self.glucose = glucose
        self.reference = reference
        self.personalReference = personalReference
        self.isBeta = isBeta
        _hasAIConsent = hasAIConsent
        self.analyze = analyze
        // Med DH4 from the start on a day the tablet is taken.
        _withDH4 = State(initialValue: supplements.taken(on: .now))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                DH4CheckInCard(store: supplements) { taken in
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.15)) { withDH4 = taken }
                }
                segmentPicker
                switch segment {
                case .nutrition:
                    NutritionDashboard(
                        store: meals, supplements: supplements, reference: reference, withDH4: $withDH4,
                        glucose: glucose.readings.isEmpty ? nil : glucose.log,
                        personalReference: personalReference, isBeta: isBeta, hasAIConsent: $hasAIConsent,
                        analyze: analyze
                    )
                case .glucose:
                    GlucoseDashboard(store: glucose, meals: meals, reference: reference, isBeta: isBeta)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .refreshable { await glucose.load() }
        .onAppear { supplements.load() }
    }

    private var segmentPicker: some View {
        HStack(spacing: 0) {
            ForEach(Segment.allCases, id: \.self) { choice in
                let selected = choice == segment
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { segment = choice }
                } label: {
                    Label(choice.rawValue, systemImage: choice.symbol)
                        .symbolVariant(selected ? .fill : .none)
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
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/**
 "Har du tagit din DH4 idag?", asked every day. Yes shows what the tablet adds; Inte än keeps a way to answer later.
 Either answer can be undone.
 */
struct DH4CheckInCard: View {
    @ObservedObject var store: SupplementStore
    /// Called with the answer, so the page can show Med DH4 at once.
    var answered: (Bool) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrate = false

    var body: some View {
        let answer = store.answer(on: .now)
        Group {
            if let answer, answer.taken {
                takenRow(answer)
            } else if answer != nil {
                notYetRow
            } else {
                question
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.2), value: answer)
        .sensoryFeedback(.success, trigger: celebrate)
    }

    private var product: SupplementProduct { store.product }

    private var pill: some View {
        Image(systemName: "pills.fill")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(KostPalette.dh4, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                pill
                VStack(alignment: .leading, spacing: 3) {
                    Text("Har du tagit din \(product.name) idag?")
                        .font(.headline)
                    Text("Den fyller på \(product.nutrients.count) vitaminer och mineraler som maten inte alltid räcker till.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Button {
                    store.record(true)
                    celebrate.toggle()
                    answered(true)
                } label: {
                    Label("Ja, idag", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.white)
                        .background(KostPalette.dh4, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                Button {
                    store.record(false)
                    answered(false)
                } label: {
                    Text("Inte än")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(GoalStyle.ink)
                        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(KostPalette.dh4.opacity(0.35), lineWidth: 1)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
    }

    private func takenRow(_ answer: SupplementCheckIn) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(KostPalette.dh4, in: Circle())
                .symbolEffect(.bounce, value: celebrate)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(product.name) tagen idag")
                    .font(.subheadline.weight(.semibold))
                Text("Kl. \(answer.time.formatted(.dateTime.hour().minute().locale(kostLocale))) · räknas in i Med \(product.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Ångra") {
                store.record(nil)
                answered(false)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KostPalette.dh4.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(KostPalette.dh4.opacity(0.2))
        }
        .transition(.opacity)
    }

    private var notYetRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "pills")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(KostPalette.dh4)
                .frame(width: 28, height: 28)
                .background(KostPalette.dh4.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            Text("\(product.name) inte tagen än idag")
                .font(.subheadline)
            Spacer(minLength: 8)
            Button {
                store.record(true)
                celebrate.toggle()
                answered(true)
            } label: {
                Text("Nu har jag tagit den")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .foregroundStyle(.white)
                    .background(KostPalette.dh4, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(GoalStyle.hairline) }
        .transition(.opacity)
    }
}
