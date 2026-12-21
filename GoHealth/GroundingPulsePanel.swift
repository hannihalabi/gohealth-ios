import SwiftUI

/**
 What white noise did to the pulse: the curve from start to end with the pulse before and after, whether it fell, and
 what that says about the vagus nerve. Shown in full screen when the sound ends and on the Grounding page, where the
 times before stand beside it.
 */
extension PulseEffect {
    var title: String {
        switch verdict {
        case .lowered: "Pulsen sjönk"
        case .unchanged: "Oförändrad puls"
        case .raised: "Pulsen steg"
        }
    }

    /// The conclusion about the nerve, as a hypothesis.
    var hypothesis: String {
        switch verdict {
        case .lowered: "Tyder på att vagusnerven aktiverades."
        case .unchanged: "Inget tydligt tecken på vagusaktivering den här gången."
        case .raised: "Inget tecken på vagusaktivering den här gången."
        }
    }

    var symbol: String {
        switch verdict {
        case .lowered: "arrow.down"
        case .unchanged: "equal"
        case .raised: "arrow.up"
        }
    }

    /// "−7", with a real minus sign.
    var signed: String { change < 0 ? "−\(-change)" : change > 0 ? "+\(change)" : "0" }

    /// On white; the dark pages have their own.
    var color: Color {
        switch verdict {
        case .lowered: Color(red: 0.05, green: 0.60, blue: 0.54)
        case .unchanged: Color(red: 0.45, green: 0.46, blue: 0.52)
        case .raised: Color(red: 0.88, green: 0.42, blue: 0.12)
        }
    }

    var glow: Color {
        switch verdict {
        case .lowered: HologramPalette.color(ListenerRenderer.calm)
        case .unchanged: Color(red: 0.74, green: 0.72, blue: 0.86)
        case .raised: HologramPalette.color(ListenerRenderer.loud)
        }
    }
}

/// The pulse from start to end as a line that goes from the pulse before to the one after.
struct GroundingPulseCurve: View {
    let run: GroundingRun
    let samples: [PulseSample]
    let effect: PulseEffect
    let from: Color
    let to: Color
    let ink: Color

    var body: some View {
        let points = curve
        Canvas { context, size in
            guard points.count > 1 else { return }
            let values = points.map(\.bpm) + [effect.before, effect.after]
            let low = (values.min() ?? 50) - 2, high = max((values.max() ?? 80) + 2, low + 10)
            let inset: CGFloat = 30
            func place(_ share: Double, _ bpm: Double) -> CGPoint {
                CGPoint(x: inset + (size.width - inset * 2) * share, y: 14 + (size.height - 28) * (high - bpm) / (high - low))
            }
            var line = Path()
            line.move(to: place(points[0].share, points[0].bpm))
            // Through the middle between the points, which bend it.
            for index in points.indices.dropFirst() {
                let a = place(points[index - 1].share, points[index - 1].bpm), b = place(points[index].share, points[index].bpm)
                line.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
            }
            line.addLine(to: place(points[points.count - 1].share, points[points.count - 1].bpm))
            let start = place(0, effect.before), end = place(1, effect.after)
            let shade = GraphicsContext.Shading.linearGradient(Gradient(colors: [from, to]), startPoint: start, endPoint: end)
            // Where the pulse was as the sound began.
            var level = Path()
            level.move(to: start)
            level.addLine(to: CGPoint(x: size.width - inset, y: start.y))
            context.stroke(level, with: .color(ink.opacity(0.28)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            context.stroke(line, with: shade, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            for (point, bpm, color, left) in [(start, effect.before, from, true), (end, effect.after, to, false)] {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)), with: .color(color))
                context.draw(Text("\(Int(bpm.rounded()))").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(ink),
                             at: CGPoint(x: left ? 10 : size.width - 10, y: point.y))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Puls från \(Int(effect.before.rounded())) till \(Int(effect.after.rounded())) slag per minut")
    }

    /// Up to 16 means through the run, so the line shows the way and not every beat.
    private var curve: [(share: Double, bpm: Double)] {
        let inside = samples.filter { $0.date >= run.start && $0.date <= run.end }
        guard run.length > 0, !inside.isEmpty else { return [] }
        let count = min(16, inside.count)
        return (0..<count).compactMap { index in
            let low = Double(index) / Double(count), high = Double(index + 1) / Double(count)
            let part = inside.filter {
                let share = $0.date.timeIntervalSince(run.start) / run.length
                return share >= low && (share < high || index == count - 1)
            }
            return part.isEmpty ? nil : ((low + high) / 2, part.reduce(0) { $0 + $1.bpm } / Double(part.count))
        }
    }
}

/// On the Grounding page: the latest time with an answer, and the ones before as steps from before to after.
struct GroundingPulsePanel: View {
    @ObservedObject var store: GroundingStore

    var body: some View {
        let latest = store.runs.last
        let answered = store.runs.filter { store.effects[$0.id] != nil }.suffix(7)
        VStack(alignment: .leading, spacing: 14) {
            PanelLabel("Puls under white noise")
            if let latest, store.effects[latest.id] == nil {
                Label("Väntar på pulsen från klockan", systemImage: "applewatch.radiowaves.left.and.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(GoalStyle.ink)
            }
            if let run = answered.last, let effect = store.effects[run.id] {
                HStack(spacing: 14) {
                    Image(systemName: effect.symbol)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(effect.color, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(effect.title).font(.headline)
                        Text(effect.hypothesis)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(effect.signed)
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .foregroundStyle(effect.color)
                            .monospacedDigit()
                        Text("slag/min").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                GroundingPulseCurve(run: run, samples: run.readings(store.healthPulse[run.id] ?? []), effect: effect,
                                    from: GroundingPalette.main, to: effect.color, ink: GoalStyle.ink)
                    .frame(height: 110)
            }
            if answered.count > 1 {
                Divider()
                history(Array(answered))
            }
            Text(hint(latest))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .goalPanel()
    }

    private func hint(_ latest: GroundingRun?) -> String {
        if let latest, latest.beats.count < 20, store.isBeta != true {
            return "Låt klockan sända puls via Bluetooth medan du lyssnar, så mäts den varje sekund."
        }
        return "Lägre puls är ett tecken på vagusaktivitet, inte ett bevis."
    }

    // Each time from the pulse before, a ring, to the one after, a dot.
    private func history(_ runs: [GroundingRun]) -> some View {
        let effects = runs.compactMap { store.effects[$0.id] }
        let low = (effects.map { min($0.before, $0.after) }.min() ?? 50) - 1
        let high = max((effects.map { max($0.before, $0.after) }.max() ?? 80) + 1, low + 8)
        let fell = effects.filter { $0.verdict == .lowered }.count
        return VStack(alignment: .leading, spacing: 10) {
            Text("Sjönk \(fell) av \(effects.count) gånger")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 0) {
                ForEach(runs) { run in
                    if let effect = store.effects[run.id] {
                        VStack(spacing: 6) {
                            Canvas { context, size in
                                func y(_ bpm: Double) -> CGFloat { 5 + (size.height - 10) * (high - bpm) / (high - low) }
                                let x = size.width / 2, a = y(effect.before), b = y(effect.after)
                                var line = Path()
                                line.move(to: CGPoint(x: x, y: a))
                                line.addLine(to: CGPoint(x: x, y: b))
                                context.stroke(line, with: .color(effect.color.opacity(0.35)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                context.fill(Path(ellipseIn: CGRect(x: x - 4, y: a - 4, width: 8, height: 8)), with: .color(.white))
                                context.stroke(Path(ellipseIn: CGRect(x: x - 4, y: a - 4, width: 8, height: 8)),
                                               with: .color(GroundingPalette.main), lineWidth: 1.5)
                                context.fill(Path(ellipseIn: CGRect(x: x - 5, y: b - 5, width: 10, height: 10)), with: .color(effect.color))
                            }
                            .frame(height: 54)
                            Text(effect.signed)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(effect.color)
                                .monospacedDigit()
                            Text(run.start.formatted(.dateTime.day().month(.defaultDigits).locale(Locale(identifier: "sv_SE"))))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pulsen sjönk \(fell) av de senaste \(effects.count) gångerna")
        }
    }
}
