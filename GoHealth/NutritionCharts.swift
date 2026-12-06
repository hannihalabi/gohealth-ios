import SwiftUI

/// Kost's colours: muted and solid, like Aktivitet's.
enum KostPalette {
    static let good = Color(red: 0.16, green: 0.50, blue: 0.38)
    static let fair = Color(red: 0.47, green: 0.66, blue: 0.40)
    static let low = Color(red: 0.86, green: 0.58, blue: 0.20)
    static let poor = Color(red: 0.80, green: 0.30, blue: 0.25)
    static let track = Color.black.opacity(0.05)

    static let protein = Color(red: 0.62, green: 0.18, blue: 0.40)
    static let carbohydrate = Color(red: 0.84, green: 0.60, blue: 0.18)
    static let fat = Color(red: 0.18, green: 0.42, blue: 0.78)

    /// GoHealth's own colour, for DH4.
    static let dh4 = Color(red: 0.73, green: 0.20, blue: 0.47)

    /// How an intake stands against its goal: reached, nearly, half and less. For a ceiling, under it is good.
    static func status(_ ratio: Double, limit: Bool = false) -> Color {
        if limit {
            return ratio <= 0.8 ? good : ratio <= 1 ? low : poor
        }
        switch ratio {
        case 1...: return good
        case 0.75..<1: return fair
        case 0.5..<0.75: return low
        default: return poor
        }
    }

    static func occasion(_ occasion: MealOccasion) -> Color {
        switch occasion {
        case .breakfast: Color(red: 0.89, green: 0.62, blue: 0.25)
        case .lunch: Color(red: 0.15, green: 0.53, blue: 0.50)
        case .dinner: Color(red: 0.30, green: 0.32, blue: 0.62)
        case .snack: Color(red: 0.78, green: 0.38, blue: 0.50)
        }
    }

    static func plate(_ part: FoodGroup.PlatePart) -> Color {
        switch part {
        case .vegetables: Color(red: 0.30, green: 0.60, blue: 0.33)
        case .starch: Color(red: 0.86, green: 0.68, blue: 0.33)
        case .protein: Color(red: 0.70, green: 0.33, blue: 0.30)
        }
    }
}

let kostLocale = Locale(identifier: "sv_SE")

/// "2 150".
func kostNumber(_ value: Double) -> String {
    Int(value.rounded()).formatted(.number.locale(kostLocale))
}

/// A section's small capitals, as on Aktivitet.
struct KostSectionLabel: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - The nutrient wheel

/// A wedge of the wheel: the nutrient and its intake as a share of the recommended intake, and what a DH4 tablet adds
/// on top, as a share too.
struct NutrientWheelEntry: Identifiable {
    let kind: NutrientKind
    let ratio: Double
    var boost: Double = 0
    var id: NutrientKind { kind }
    var total: Double { ratio + boost }
}

/**
 Every vitamin and mineral, fibre, omega-3 and protein as a wedge around a circle: the wedge reaches the dashed ring
 at the recommended intake and the edge at one and a half times it. A tap picks a nutrient; a tap in the middle lets go.
 */
struct NutrientWheel<Center: View>: View, Animatable {
    typealias Entry = NutrientWheelEntry

    let entries: [Entry]
    @Binding var selection: NutrientKind?
    var grown: CGFloat = 1
    /// How far DH4's part has grown out of the food's, 0 to 1, so switching to Med DH4 can play.
    var boostShown: CGFloat = 1
    @ViewBuilder var center: () -> Center

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(grown, boostShown) }
        set { grown = newValue.first; boostShown = newValue.second }
    }

    private let ceiling = 1.5

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let outer = size / 2 - 16
            let inner = outer * 0.38
            let middle = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            ZStack {
                Canvas { context, _ in
                    draw(in: &context, middle: middle, inner: inner, outer: outer)
                }
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    Text(entry.kind.symbol)
                        .font(.system(size: 9.5, weight: selection == entry.kind ? .bold : .semibold))
                        .foregroundStyle(selection == entry.kind ? GoalStyle.ink : .secondary)
                        .position(point(middle, radius: outer + 9, angle: angle(index) + step / 2))
                }
                center()
                    .frame(width: inner * 1.7)
                    .position(middle)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                select(at: tap.location, middle: middle, inner: inner, outer: outer)
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityRepresentation {
            VStack {
                ForEach(entries) { entry in
                    Button(entry.boost > 0
                           ? "\(entry.kind.title), \(Int((entry.total * 100).rounded())) procent av rekommenderat intag, varav DH4 \(Int((entry.boost * 100).rounded())) procent"
                           : "\(entry.kind.title), \(Int((entry.ratio * 100).rounded())) procent av rekommenderat intag") {
                        selection = entry.kind
                    }
                }
            }
        }
    }

    private var step: Double { 2 * .pi / Double(max(entries.count, 1)) }

    private func angle(_ index: Int) -> Double { -.pi / 2 + step * Double(index) }

    private func point(_ middle: CGPoint, radius: CGFloat, angle: Double) -> CGPoint {
        CGPoint(x: middle.x + radius * cos(angle), y: middle.y + radius * sin(angle))
    }

    private func sector(_ middle: CGPoint, from inner: CGFloat, to outer: CGFloat, start: Double, end: Double) -> Path {
        Path { path in
            path.addArc(center: middle, radius: outer, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
            path.addArc(center: middle, radius: inner, startAngle: .radians(end), endAngle: .radians(start), clockwise: true)
            path.closeSubpath()
        }
    }

    private func draw(in context: inout GraphicsContext, middle: CGPoint, inner: CGFloat, outer: CGFloat) {
        let gap = 0.035
        for (index, entry) in entries.enumerated() {
            let start = angle(index) + gap / 2, end = angle(index) + step - gap / 2
            context.fill(sector(middle, from: inner, to: outer, start: start, end: end), with: .color(KostPalette.track))
            let faded = selection != nil && selection != entry.kind
            let reach = inner + (outer - inner) * CGFloat(min(entry.ratio, ceiling) / ceiling) * grown
            if reach > inner + 0.5 {
                context.fill(sector(middle, from: inner, to: reach, start: start, end: end),
                             with: .color(KostPalette.status(entry.ratio).opacity(faded ? 0.35 : 1)))
            }
            // DH4 grows out from where the food ends, in GoHealth's colour.
            let boosted = min(entry.ratio + entry.boost * Double(boostShown), ceiling)
            let boostReach = inner + (outer - inner) * CGFloat(boosted / ceiling) * grown
            if entry.boost > 0, boostReach > reach + 0.5 {
                context.fill(sector(middle, from: reach, to: boostReach, start: start, end: end),
                             with: .color(KostPalette.dh4.opacity(faded ? 0.3 : 0.9)))
            }
        }
        // The recommended intake.
        let full = inner + (outer - inner) / CGFloat(ceiling)
        context.stroke(Path(ellipseIn: CGRect(x: middle.x - full, y: middle.y - full, width: full * 2, height: full * 2)),
                       with: .color(GoalStyle.ink.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
        context.stroke(Path(ellipseIn: CGRect(x: middle.x - inner, y: middle.y - inner, width: inner * 2, height: inner * 2)),
                       with: .color(GoalStyle.hairline), lineWidth: 1)
    }

    private func select(at location: CGPoint, middle: CGPoint, inner: CGFloat, outer: CGFloat) {
        let dx = location.x - middle.x, dy = location.y - middle.y
        let distance = sqrt(dx * dx + dy * dy)
        guard distance >= inner, distance <= outer + 22, !entries.isEmpty else {
            selection = nil
            return
        }
        var turned = atan2(dy, dx) + .pi / 2
        if turned < 0 { turned += 2 * .pi }
        let index = min(entries.count - 1, Int(turned / step))
        let kind = entries[index].kind
        selection = selection == kind ? nil : kind
    }
}

// MARK: - Bars

/// A ceiling as a bar: the bar is the intake, the black mark the ceiling, the track one and a half times it.
struct LimitBar: View {
    let kind: NutrientKind
    let intake: Double
    let limit: Double
    var grown: CGFloat = 1

    private let ceiling = 1.5

    var body: some View {
        let ratio = limit > 0 ? intake / limit : 0
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(kind.title)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                Text("\(kind.format(intake)) / \(kind == .salt ? "5,75" : kind.format(limit)) \(kind.unit)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(KostPalette.track)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(KostPalette.status(ratio, limit: true))
                        .frame(width: geometry.size.width * CGFloat(min(ratio, ceiling) / ceiling) * grown)
                    Rectangle()
                        .fill(GoalStyle.ink)
                        .frame(width: 2, height: 14)
                        .offset(x: geometry.size.width / CGFloat(ceiling) - 1)
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.title): \(kind.format(intake)) av högst \(kind.format(limit)) \(kind.unit)")
    }
}

/// A macronutrient's share of the energy on a scale from 0 to 70 percent, with the recommended range shaded.
struct MacroRangeRow: View {
    let title: String
    let color: Color
    /// Percent of the energy.
    let value: Double
    let range: ClosedRange<Double>
    var grown: CGFloat = 1

    private let scale = 70.0

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.footnote)
                .frame(width: 84, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(KostPalette.track).frame(height: 4)
                    Rectangle()
                        .fill(color.opacity(0.18))
                        .frame(width: width * CGFloat((range.upperBound - range.lowerBound) / scale), height: 12)
                        .offset(x: width * CGFloat(range.lowerBound / scale))
                    Circle()
                        .fill(color)
                        .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                        .frame(width: 12, height: 12)
                        .offset(x: width * CGFloat(min(value, scale) / scale) * grown - 6)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 14)
            Text("\(Int(value.rounded())) %")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .frame(width: 40, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(Int(value.rounded())) procent av energin, rekommenderat \(Int(range.lowerBound)) till \(Int(range.upperBound))")
    }
}

/// The day's energy as one bar: a segment per meal in the meal's colour, against the reference intake.
struct MealEnergyBar: View {
    let meals: [Meal]
    let reference: Double
    var grown: CGFloat = 1

    var body: some View {
        let scale = max(reference * 1.25, meals.reduce(0) { $0 + $1.totals[.energy] })
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(KostPalette.track)
                HStack(spacing: 1.5) {
                    ForEach(meals) { meal in
                        Rectangle()
                            .fill(KostPalette.occasion(meal.occasion))
                            .frame(width: max(2, width * CGFloat(meal.totals[.energy] / scale) * grown - 1.5))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                Rectangle()
                    .fill(GoalStyle.ink)
                    .frame(width: 2, height: 22)
                    .offset(x: width * CGFloat(reference / scale) - 1)
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

/// Protein, carbohydrate and fat as shares of a thin bar.
struct MacroSplitBar: View {
    let amounts: NutrientAmounts

    var body: some View {
        let shares = amounts.energyShares ?? (0, 0, 0)
        GeometryReader { geometry in
            HStack(spacing: 1) {
                Rectangle().fill(KostPalette.protein).frame(width: geometry.size.width * shares.protein)
                Rectangle().fill(KostPalette.carbohydrate).frame(width: geometry.size.width * shares.carbohydrate)
                Rectangle().fill(KostPalette.fat)
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

// MARK: - The plate model

/// The meal on a plate, drawn from the top clockwise: vegetables, then potatoes or grains, then protein. The dashed
/// lines are where the plate model puts the parts: half vegetables, a quarter each of the other two.
struct PlateModelView: View {
    let shares: [FoodGroup.PlatePart: Double]
    var grown: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let rim = min(size.width, size.height) / 2
            let food = rim * 0.80
            context.fill(Path(ellipseIn: CGRect(x: middle.x - rim, y: middle.y - rim, width: rim * 2, height: rim * 2)),
                         with: .color(.white))
            context.stroke(Path(ellipseIn: CGRect(x: middle.x - rim + 0.5, y: middle.y - rim + 0.5,
                                                  width: rim * 2 - 1, height: rim * 2 - 1)),
                           with: .color(GoalStyle.hairline), lineWidth: 1)
            context.stroke(Path(ellipseIn: CGRect(x: middle.x - food - 4, y: middle.y - food - 4,
                                                  width: (food + 4) * 2, height: (food + 4) * 2)),
                           with: .color(GoalStyle.hairline), lineWidth: 1)

            var start = -Double.pi / 2
            for part in FoodGroup.PlatePart.allCases {
                let share = (shares[part] ?? 0) * Double(grown)
                guard share > 0 else { continue }
                let end = start + share * 2 * .pi
                let wedge = Path { path in
                    path.move(to: middle)
                    path.addArc(center: middle, radius: food, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
                    path.closeSubpath()
                }
                context.fill(wedge, with: .color(KostPalette.plate(part)))
                context.stroke(wedge, with: .color(.white), lineWidth: 1.5)
                start = end
            }

            for turn in [0.0, 0.5, 0.75] {
                let angle = -Double.pi / 2 + turn * 2 * .pi
                let line = Path { path in
                    path.move(to: middle)
                    path.addLine(to: CGPoint(x: middle.x + rim * cos(angle), y: middle.y + rim * sin(angle)))
                }
                context.stroke(line, with: .color(GoalStyle.ink.opacity(0.7)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(FoodGroup.PlatePart.allCases.map {
            "\($0.title) \(Int(((shares[$0] ?? 0) * 100).rounded())) procent"
        }.joined(separator: ", "))
    }
}

// MARK: - The viewfinder

/// Four corner marks, as in a camera's viewfinder.
struct ViewfinderCorners: Shape {
    var length: CGFloat = 18

    func path(in rect: CGRect) -> Path {
        Path { path in
            for (x, y, dx, dy) in [(rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1.0, 1.0),
                                   (rect.minX, rect.maxY, 1.0, -1.0), (rect.maxX, rect.maxY, -1.0, -1.0)] {
                path.move(to: CGPoint(x: x + length * dx, y: y))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x, y: y + length * dy))
            }
        }
    }
}
