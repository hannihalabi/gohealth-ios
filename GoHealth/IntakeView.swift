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

    @ObservedObject var meals: MealStore
    @ObservedObject var supplements: SupplementStore
    @ObservedObject var glucose: GlucoseStore
    let reference: NutritionReference
    let nights: [SleepNight]
    let nightPulse: [Date: Double]
    var personalReference = true
    var isBeta = false
    @Binding var hasAIConsent: Bool
    let analyze: (Data, String?) async throws -> MealAnalysis

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage("intakeSegment") private var segment = Segment.nutrition

    init(meals: MealStore, supplements: SupplementStore, glucose: GlucoseStore, reference: NutritionReference,
         nights: [SleepNight] = [], nightPulse: [Date: Double] = [:], personalReference: Bool = true, isBeta: Bool = false, hasAIConsent: Binding<Bool>,
         analyze: @escaping (Data, String?) async throws -> MealAnalysis) {
        self.meals = meals
        self.supplements = supplements
        self.glucose = glucose
        self.reference = reference
        self.nights = nights
        self.nightPulse = nightPulse
        self.personalReference = personalReference
        self.isBeta = isBeta
        _hasAIConsent = hasAIConsent
        self.analyze = analyze
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                segmentPicker
                switch segment {
                case .nutrition:
                    NutritionDashboard(
                        store: meals, supplements: supplements, reference: reference,
                        glucose: glucose.readings.isEmpty ? nil : glucose.log, nights: nights, nightPulse: nightPulse,
                        personalReference: personalReference, isBeta: isBeta, hasAIConsent: $hasAIConsent,
                        analyze: analyze
                    )
                    .transition(.identity)
                case .glucose:
                    // No cross-fade: the chart is simply there and only its line moves.
                    GlucoseDashboard(store: glucose, meals: meals, reference: reference, isBeta: isBeta)
                        .transition(.identity)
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
