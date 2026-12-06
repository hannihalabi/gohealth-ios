import SwiftUI

/**
 Intag: what goes in and what it does. At the top, every day, the question whether DH4 is taken; under it Kost, the
 photographed meals and their nutrients, and Blodsocker, the sensor on the left shoulder.
 */
struct IntakeDashboard: View {
    enum Segment: String, CaseIterable {
        case nutrition = "Kost"
        case glucose = "Blodsocker"
    }

    /// Where answering yes to DH4 scrolls: the vitamins and minerals, or DH4's panel before there are meals.
    static let dh4Anchor = "intakeDH4"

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
    @State private var span = NutritionSpan.week
    /// Today's DH4 in the wheel, 0 to 1, and whether the count includes it yet.
    @State private var dh4Fill: CGFloat
    @State private var dh4Counted: Bool
    @State private var fill: Task<Void, Never>?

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
        _dh4Fill = State(initialValue: 1)
        _dh4Counted = State(initialValue: true)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    DH4CheckInCard(store: supplements) { taken in answered(taken, proxy: proxy) }
                    segmentPicker
                    switch segment {
                    case .nutrition:
                        NutritionDashboard(
                            store: meals, supplements: supplements, reference: reference, span: $span,
                            dh4Fill: dh4Fill, dh4Counted: dh4Counted,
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
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .refreshable { await glucose.load() }
        .onAppear { supplements.load() }
        .onDisappear { fill?.cancel() }
        .sensoryFeedback(.success, trigger: dh4Counted) { _, counted in counted }
    }

    /**
     Yes: down to the vitamins and minerals, a moment to see where the food alone leaves them, then DH4 fills the
     wheel and the count follows. Undoing takes DH4 out again.
     */
    private func answered(_ taken: Bool, proxy: ScrollViewProxy) {
        fill?.cancel()
        guard taken else {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) {
                dh4Fill = 0
                dh4Counted = false
            }
            return
        }
        // The tablet is recorded now, but its part of the wheel starts empty.
        dh4Fill = 0
        dh4Counted = false
        if reduceMotion {
            segment = .nutrition
            span = .today
            proxy.scrollTo(Self.dh4Anchor, anchor: .top)
            dh4Fill = 1
            dh4Counted = true
            return
        }
        fill = Task { @MainActor in
            if segment != .nutrition {
                segment = .nutrition
                try? await Task.sleep(for: .milliseconds(200))
            }
            withAnimation(.easeInOut(duration: 0.25)) { span = .today }
            // Let the question fold away before scrolling.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.8)) { proxy.scrollTo(Self.dh4Anchor, anchor: .top) }
            try? await Task.sleep(for: .milliseconds(1_800))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 1.6, bounce: 0.12)) { dh4Fill = 1 }
            try? await Task.sleep(for: .milliseconds(1_100))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.5)) { dh4Counted = true }
        }
    }

    private var segmentPicker: some View {
        HStack(spacing: 0) {
            ForEach(Segment.allCases, id: \.self) { choice in
                let selected = choice == segment
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { segment = choice }
                } label: {
                    HStack(spacing: 7) {
                        switch choice {
                        case .nutrition:
                            IntakeSymbol(filled: selected, showsArrow: false)
                                .frame(width: 19, height: 19)
                        case .glucose:
                            Image(systemName: "drop")
                                .symbolVariant(selected ? .fill : .none)
                        }
                        Text(choice.rawValue)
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
}

// MARK: - The symbol

/**
 Intag's own symbol: an arrow and a leaf going down into a bowl, for what goes in. Drawn on a 24-point grid with
 SF Symbols' stroke weight, outlined when idle and filled when selected; without the arrow it is Kost's salad bowl.
 */
struct IntakeSymbol: View {
    var filled = false
    var showsArrow = true

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let line = side / 24
            ZStack {
                if filled {
                    IntakeBowl().fill()
                } else {
                    IntakeBowl().stroke(style: StrokeStyle(lineWidth: 1.8 * line, lineJoin: .round))
                }
                if showsArrow {
                    IntakeArrow()
                        .stroke(style: StrokeStyle(lineWidth: 2 * line, lineCap: .round, lineJoin: .round))
                        .offset(x: -3.5 * line)
                }
                Group {
                    if filled {
                        IntakeLeaf().fill()
                    } else {
                        IntakeLeaf().stroke(style: StrokeStyle(lineWidth: 1.5 * line, lineJoin: .round))
                    }
                }
                .offset(x: (showsArrow ? 0.5 : -3) * line, y: showsArrow ? 0 : 1 * line)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private struct IntakeBowl: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(2.5, 13))
        path.addLine(to: p(21.5, 13))
        path.addCurve(to: p(12, 21.5), control1: p(21.5, 18.2), control2: p(17.2, 21.5))
        path.addCurve(to: p(2.5, 13), control1: p(6.8, 21.5), control2: p(2.5, 18.2))
        path.closeSubpath()
        return path
    }
}

private struct IntakeArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(12, 3))
        path.addLine(to: p(12, 10))
        path.move(to: p(8.6, 6.8))
        path.addLine(to: p(12, 10.2))
        path.addLine(to: p(15.4, 6.8))
        return path
    }
}

private struct IntakeLeaf: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(12, 10.5))
        path.addCurve(to: p(18.5, 2.5), control1: p(12, 6), control2: p(14.5, 3))
        path.addCurve(to: p(12, 10.5), control1: p(19.5, 7), control2: p(16.5, 10))
        path.closeSubpath()
        return path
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
                Text("Kl. \(answer.time.formatted(.dateTime.hour().minute().locale(kostLocale))) · fyller på vitaminer och mineraler")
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
