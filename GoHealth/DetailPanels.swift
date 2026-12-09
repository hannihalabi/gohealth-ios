import SwiftUI

/**
 The pieces Träning and Steg share: a section label, a ring that fills, a number that counts up, a medal tile for a
 personal best, a streak bar towards the record, and how a panel comes alive as it appears.
 */
enum DetailPalette {
    static let gold = Color(red: 0.84, green: 0.60, blue: 0.10)
    static let goldLight = Color(red: 0.98, green: 0.80, blue: 0.36)
    static let flame = [Color(red: 0.98, green: 0.62, blue: 0.20), Color(red: 0.86, green: 0.24, blue: 0.32)]
    static let better = Color(red: 0.12, green: 0.55, blue: 0.33)
    static let tile = Color(red: 0.975, green: 0.976, blue: 0.982)
}

/// A panel's small capital heading.
struct PanelLabel: View {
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

/// A ring that fills clockwise from the top; past a full lap a second lap runs over the first.
struct ProgressRing: View, Animatable {
    var progress: Double
    let color: Color
    let lineWidth: CGFloat
    /// Where the fill starts; the ring's own colour by default.
    var startColor: Color? = nil

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let first = min(max(progress, 0), 1)
        let lap = min(max(progress - 1, 0), 1)
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round)
        ZStack {
            Circle().stroke(color.opacity(0.14), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: first)
                .stroke(AngularGradient(colors: [startColor ?? color.opacity(0.6), color], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(360 * max(first, 0.01))),
                        style: style)
                .rotationEffect(.degrees(-90))
            if lap > 0 {
                Circle()
                    .trim(from: 0, to: lap)
                    .stroke(color, style: style)
                    .rotationEffect(.degrees(-90))
                    .shadow(color: .black.opacity(0.22), radius: 2)
            }
        }
        .padding(lineWidth / 2)
    }
}

/// A number that counts as it animates: "58", with `grouped` "8 424", with a decimal "6,2".
struct CountingText: View, Animatable {
    var value: Double
    var grouped = false
    var decimals = 0

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let swedish = Locale(identifier: "sv_SE")
        let whole = Int(value.rounded())
        Text(decimals > 0 ? value.formatted(.number.precision(.fractionLength(decimals)).locale(swedish))
             : grouped ? whole.formatted(.number.locale(swedish)) : "\(whole)")
            .monospacedDigit()
    }
}

/// A personal best: a gold medal, the value large, what it is and when. A new best gets a gold edge, a badge and one
/// sweep of light; a streak still going gets a badge in `ongoingColor`.
struct RecordTile: View {
    enum Badge {
        case new, ongoing
    }

    let symbol: String
    let title: String
    let value: (String, String)
    let detail: String
    let badge: Badge?
    let index: Int
    var ongoingColor: Color = BalancePalette.training

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var shine: CGFloat = -0.8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [DetailPalette.goldLight, DetailPalette.gold],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 30, height: 30)
                .shadow(color: DetailPalette.gold.opacity(0.3), radius: 3, y: 1)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge == .new ? "NYTT" : "PÅGÅR")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.6)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(badge == .new ? DetailPalette.gold : ongoingColor, in: Capsule())
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                (Text(value.0).font(.system(size: 24, weight: .bold, design: .rounded))
                    + Text(" \(value.1)").font(.caption.weight(.semibold)).foregroundColor(.secondary))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if badge == .new {
                shape.fill(LinearGradient(colors: [DetailPalette.goldLight.opacity(0.22), .white],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                shape.fill(DetailPalette.tile)
            }
        }
        .overlay {
            shape.strokeBorder(badge == .new ? DetailPalette.gold.opacity(0.35) : GoalStyle.hairline)
        }
        .overlay {
            if badge == .new && !reduceMotion {
                GeometryReader { geometry in
                    LinearGradient(colors: [.clear, .white.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geometry.size.width * 0.45, height: geometry.size.height * 1.8)
                        .rotationEffect(.degrees(18))
                        .offset(x: geometry.size.width * shine, y: -geometry.size.height * 0.4)
                }
                .clipShape(shape)
                .allowsHitTesting(false)
            }
        }
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 10)
        .onAppear {
            guard !shown else { return }
            if reduceMotion { shown = true; return }
            withAnimation(.easeOut(duration: 0.4).delay(0.06 * Double(index))) { shown = true }
            withAnimation(.easeInOut(duration: 1.1).delay(0.5 + 0.06 * Double(index))) { shine = 1.6 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value.0) \(value.1), \(detail)\(badge == .new ? ", nytt" : "")")
    }
}

/// The streak towards the record: one segment per period, filled one after the other as `shown` runs to 1. The period
/// going on now, if it has not reached the goal yet, fills as far as it has come. Past twelve it is one bar.
struct StreakBar: View {
    let current: Int
    let best: Int
    /// Whether the period going on now has yet to reach the goal.
    let pending: Bool
    /// How far it has come, 0 to 1.
    let partial: Double
    let shown: CGFloat
    /// "veckor" or "dagar", for VoiceOver.
    let unit: String

    var body: some View {
        let open = pending ? 1 : 0
        let count = max(best, current + open)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if count <= 12 {
                    HStack(spacing: 4) {
                        ForEach(0..<count, id: \.self) { index in
                            segment(fill(index) * stagger(index, of: count), isNow: pending && index == current)
                        }
                    }
                } else {
                    segment((Double(current) + (pending ? partial : 0)) / Double(count) * shown, isNow: false)
                }
                Image(systemName: "trophy.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [DetailPalette.goldLight, DetailPalette.gold],
                                                    startPoint: .top, endPoint: .bottom))
            }
            .frame(height: 18)
            HStack {
                Text("Nu \(current)")
                Spacer()
                Text("Rekord \(max(best, current))")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Svit \(current) \(unit), rekord \(max(best, current)) \(unit)")
    }

    private func fill(_ index: Int) -> Double {
        if index < current { return 1 }
        if pending && index == current { return min(max(partial, 0), 1) }
        return 0
    }

    /// 0 to 1 for a segment as `shown` sweeps across them all.
    private func stagger(_ index: Int, of count: Int) -> Double {
        min(max(Double(shown) * Double(count) - Double(index), 0), 1)
    }

    private func segment(_ fill: Double, isNow: Bool) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.06))
                Capsule()
                    .fill(LinearGradient(colors: DetailPalette.flame, startPoint: .leading, endPoint: .trailing))
                    .opacity(isNow ? 0.6 : 1)
                    .frame(width: geometry.size.width * fill)
            }
        }
        .frame(height: 10)
    }
}

/// The flame in a warm circle that heads a streak.
struct StreakFlame: View {
    let shown: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: DetailPalette.flame, startPoint: .top, endPoint: .bottom))
            Image(systemName: "flame.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .scaleEffect(0.7 + 0.3 * shown, anchor: .bottom)
        }
        .frame(width: 50, height: 50)
        .accessibilityHidden(true)
    }
}

/// Runs `shown` from 0 to 1 when the view first appears, at once with reduced motion.
struct Reveal: ViewModifier {
    @Binding var shown: CGFloat
    var duration = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.onAppear {
            guard shown < 1 else { return }
            if reduceMotion {
                shown = 1
            } else {
                withAnimation(.easeOut(duration: duration).delay(0.15)) { shown = 1 }
            }
        }
    }
}

/// A panel rises into place as it scrolls up into view; leaving at the top it stays as it is.
struct PanelEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.scrollTransition(.animated(.easeOut(duration: 0.45)).threshold(.visible(0.1))) { view, phase in
                view
                    .opacity(phase == .bottomTrailing ? 0 : 1)
                    .offset(y: phase == .bottomTrailing ? 26 : 0)
                    .scaleEffect(phase == .bottomTrailing ? 0.97 : 1)
            }
        }
    }
}

/// A trend chip: an arrow and "+12 %" in green, or "−8 %" in orange; nothing for no change.
struct ChangeChip: View {
    let percent: Int
    var label: String? = nil

    var body: some View {
        if percent != 0 {
            let up = percent > 0
            let color = up ? DetailPalette.better : BalancePalette.energy
            HStack(spacing: 3) {
                Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                Text("\(up ? "+" : "−")\(abs(percent)) %")
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.1), in: Capsule())
            .accessibilityLabel(label ?? "\(percent) procent")
        }
    }
}
