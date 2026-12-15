import SwiftUI
import simd

/**
 Grounding's brain as a hologram: the grey bust from Hem, see-through, turning slowly, with the brain inside. The five
 parts that grounding works on light up in turn as today's ten minutes fill; the amygdala starts as a red alarm and
 calms. A scan line sweeps the head as on Hem. Drag to turn it; a tap on a label turns to that part.
 */
struct BrainHologram: View {
    /// Today's share of the goal, 0 to 1.
    let progress: Double
    /// The breathing clip's position, for the head to breathe with it; nil when it is not playing.
    var breathing: (position: Double, at: Date)?
    @Binding var selected: BrainRegion?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = HologramSpin()
    @State private var dragFrom: Float?
    @State private var onScreen = true

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            // Forty frames a second: smooth for a slow turn, and easier on the battery than sixty.
            TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : 1.0 / 40, paused: !onScreen)) { timeline in
                let date = timeline.date
                let frame = BrainFrame(
                    yaw: spin.value(at: date, auto: autoTurns),
                    time: date.timeIntervalSinceReferenceDate,
                    progress: progress,
                    breath: breathing.map { BrainRenderer.breath(at: $0.position + date.timeIntervalSince($0.at)) },
                    selected: selected,
                    moves: !reduceMotion
                )
                Canvas(rendersAsynchronously: true) { context, size in
                    BrainRenderer.draw(context, size: size, frame: frame)
                }
                .overlay {
                    ForEach(BrainRegion.allCases) { region in
                        let slot = BrainRenderer.slot(region, in: size)
                        label(region, alignment: slot.minX < size.width / 2 ? .leading : .trailing)
                            .frame(width: slot.width, height: slot.height,
                                   alignment: slot.minX < size.width / 2 ? .leading : .trailing)
                            .position(x: slot.midX, y: slot.midY)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let breath = frame.breath {
                        Text(BrainRenderer.inhaling(breathing!.position + date.timeIntervalSince(breathing!.at))
                             ? "Andas in" : "Andas ut")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(BrainRenderer.color(BrainRenderer.accent))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.85), in: Capsule())
                            .overlay { Capsule().strokeBorder(BrainRenderer.color(BrainRenderer.accent).opacity(0.25)) }
                            .scaleEffect(0.94 + 0.08 * breath)
                            .padding(.bottom, 6)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(drag)
        }
        .onScreen($onScreen)
        // A part chosen before the view was made again, after a change of tab: turn to it at once.
        .onAppear {
            if let selected { spin.set(selected.yaw, at: Date()) }
        }
        .onChange(of: selected) { _, region in
            let now = Date()
            if let region {
                spin.turn(to: region.yaw, at: now, auto: autoTurns)
            } else {
                spin.hold(at: now, auto: false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Hjärnan med fem områden som grounding tränar")
    }

    private var autoTurns: Bool { selected == nil && dragFrom == nil && !reduceMotion }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let now = Date()
                if dragFrom == nil {
                    dragFrom = spin.value(at: now, auto: autoTurns)
                }
                spin.set(dragFrom! + Float(value.translation.width) * 0.012, at: now)
            }
            .onEnded { _ in
                spin.hold(at: Date(), auto: false)
                dragFrom = nil
            }
    }

    private func label(_ region: BrainRegion, alignment: HorizontalAlignment) -> some View {
        let activation = region.activation(progress)
        let chosen = selected == region
        return HologramTag(title: region.short, status: BrainRenderer.status(region, activation),
                           color: HologramPalette.color(region.rgb), active: activation > 0, chosen: chosen,
                           done: activation >= 1, alarm: region == .amygdala && activation == 0, alignment: alignment) {
            withAnimation(.easeInOut(duration: 0.25)) { selected = chosen ? nil : region }
        }
        .accessibilityLabel("\(region.title), \(region.role): \(BrainRenderer.status(region, activation))")
    }
}

struct BrainFrame {
    var yaw: Float
    /// A little from above, so the top of the head shows.
    var pitch: Float = 0.14
    var time: Double
    var progress: Double
    /// 0 to 1 through a breath, while the breathing clip plays.
    var breath: Double?
    var selected: BrainRegion?
    /// Scan line and pulses; off with Reduce Motion.
    var moves = true
}

enum BrainRenderer {
    static let accent = HologramPalette.accent
    static let grey = HologramPalette.grey
    static let tissue = SIMD3<Float>(0.40, 0.36, 0.50)
    static let alarm = SIMD3<Float>(0.88, 0.18, 0.20)
    static let distance: Float = 7.5

    static func color(_ rgb: SIMD3<Float>) -> Color { HologramPalette.color(rgb) }

    /// In over four seconds, out over six: 0 to 1 and back.
    static func breath(at position: Double) -> Double {
        let cycle = position.truncatingRemainder(dividingBy: 10)
        return cycle < 4 ? 0.5 - 0.5 * cos(.pi * cycle / 4) : 0.5 + 0.5 * cos(.pi * (cycle - 4) / 6)
    }

    static func inhaling(_ position: Double) -> Bool { position.truncatingRemainder(dividingBy: 10) < 4 }

    static func status(_ region: BrainRegion, _ activation: Double) -> String {
        switch (region, activation) {
        case (.amygdala, 0): "Larm på"
        case (.amygdala, 1...): "Lugn"
        case (.amygdala, _): "Lugnar \(Int(activation * 100)) %"
        case (_, 0): "Låst"
        case (_, 1...): "Aktiv"
        default: "\(Int(activation * 100)) %"
        }
    }

    /// Where each label sits: the prefrontal cortex, the amygdala and the insula on the left, the sense of touch and
    /// the vagus nerve on the right.
    static func slot(_ region: BrainRegion, in size: CGSize) -> CGRect {
        switch region {
        case .prefrontal: HologramLabel.slot(left: true, at: 0.13, in: size)
        case .amygdala: HologramLabel.slot(left: true, at: 0.38, in: size)
        case .insula: HologramLabel.slot(left: true, at: 0.60, in: size)
        case .sensory: HologramLabel.slot(left: false, at: 0.10, in: size)
        case .vagus: HologramLabel.slot(left: false, at: 0.62, in: size)
        }
    }

    static func draw(_ context: GraphicsContext, size: CGSize, frame: BrainFrame) {
        let model = BrainModel.shared
        let camera = HologramCamera(size: size, top: BrainModel.top, bottom: BrainModel.bottom, distance: distance,
                                    yaw: frame.yaw, pitch: frame.pitch, scale: 1 + Float(frame.breath ?? 0) * 0.018)
        let unit = Float(size.height) / 380
        let time = frame.time
        let light = simd_normalize(SIMD3<Float>(-0.45, 0.65, 0.62))
        let activations = BrainRegion.allCases.map { Float($0.activation(frame.progress)) }

        // The scan line runs from the top of the head to the chin in three seconds, then rests.
        let sweep = frame.moves ? (time.truncatingRemainder(dividingBy: 4.6)) / 3.2 : 2
        let scanY: Float? = sweep <= 1 ? BrainModel.top - Float(sweep) * 2.3 : nil

        // Each region's colour now: the amygdala from alarm red to calm, the others from grey to their own.
        let amygdala = activations[0]
        let calmPulse = Float(0.5 + 0.5 * sin(time * 1.7))
        let alarmPulse = frame.moves ? Float(0.5 + 0.5 * sin(time * 7.5)) : 0.6
        var regionColor: [SIMD3<Float>] = BrainRegion.allCases.map { region in
            simd_mix(tissue, region.rgb, SIMD3(repeating: activations[region.rawValue]))
        }
        regionColor[0] = simd_mix(alarm, accent, SIMD3(repeating: amygdala))
        // Colours by index: grey skin, magenta edge, tissue, then the five regions.
        let palette: [SIMD3<Float>] = [grey, accent, tissue] + regionColor

        var dots = DotBatch(unit: unit)

        let dim: Float = frame.selected == nil ? 1 : 0.4
        for point in model.points {
            let (screen, r) = camera.project(point.position)
            let depth = min(max((r.z + 1.0) / 2.0, 0), 1)
            let near: Float = scanY.map { abs(point.position.y - $0) < 0.045 ? 1 : 0 } ?? 0
            switch point.part {
            case .head:
                let normal = camera.rotate(point.normal)
                let facing = normal.z
                let rim = pow(1 - abs(facing), 3)
                let lambert = max(simd_dot(normal, light), 0)
                var alpha = 0.07 + 0.4 * pow(lambert, 1.3) * (facing > 0 ? 1 : 0.22) + rim * 0.4 + near * 0.4
                if point.position.y < -1.55 { alpha *= max((point.position.y - BrainModel.bottom) / 0.37, 0) }
                dots.add(screen, color: rim > 0.42 || near > 0 ? 1 : 0, alpha: alpha, size: 0)
            case .cortex, .cerebellum, .stem, .core, .nerve:
                var alpha: Float
                var color = 2
                var size = point.part == .core ? 3 : point.part == .nerve ? 2 : 1
                let normal = camera.rotate(point.normal)
                let lit = point.normal == .zero ? 0.8 : 0.55 + 0.45 * max(simd_dot(normal, light), 0)
                let ridge = point.part == .cortex ? pow(point.shade, 1.6) : point.shade
                alpha = (0.05 + 0.6 * ridge) * lit * (0.35 + 0.65 * depth)
                if let region = point.region {
                    let a = activations[region.rawValue]
                    color = 3 + region.rawValue
                    alpha = alpha * (0.9 + 1.1 * a) + a * 0.12
                    switch region {
                    case .amygdala:
                        alpha = 0.35 + 0.4 * (1 - a) * alarmPulse + 0.25 * a * calmPulse
                    case .sensory where point.part == .cerebellum:
                        alpha *= 0.7
                    case .vagus where point.part == .nerve:
                        // Signals travel down the nerve once it is awake.
                        let wave = frame.moves ? Float((time * 0.45).truncatingRemainder(dividingBy: 1)) : 0.5
                        let distance = abs(point.shade - wave)
                        alpha = 0.18 + 0.3 * a + (distance < 0.06 ? a * 0.55 : 0)
                        size = distance < 0.06 && a > 0 ? 3 : 2
                    default:
                        break
                    }
                    if frame.selected != nil && frame.selected != region { alpha *= dim }
                    if frame.selected == region { alpha = min(alpha * 1.5 + 0.1, 1) }
                } else {
                    alpha *= dim
                }
                if near > 0 && point.part != .core { alpha += 0.15 }
                dots.add(screen, color: color, alpha: min(alpha, 1), size: size)
            }
        }

        // A projector's rings under the bust, turning with it.
        var rings = Path()
        for ring: Float in [1.12, 1.32] {
            for step in 0..<72 where step % 3 != 0 || ring > 1.2 {
                let angle = Float(step) / 72 * 2 * .pi
                let (point, _) = camera.project([cos(angle) * ring, BrainModel.bottom + 0.06, sin(angle) * ring * 0.55])
                let radius = CGFloat(0.8 * unit)
                rings.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            }
        }
        context.fill(rings, with: .color(color(accent).opacity(0.28)))

        // Glows behind the lit parts.
        for region in BrainRegion.allCases {
            let a = activations[region.rawValue]
            let glow: Float = region == .amygdala ? max(a * (0.5 + 0.3 * calmPulse), (1 - a) * alarmPulse * 0.8) : a
            guard glow > 0.02, let anchors = model.anchors[region] else { continue }
            let tint = region == .amygdala ? regionColor[0] : region.rgb
            let focus: Float = frame.selected == nil || frame.selected == region ? 1 : 0.35
            for anchor in anchors {
                let (point, r) = camera.project(anchor)
                let base: Float = region == .vagus ? 30 : region == .sensory ? 17 : 24
                let radius = CGFloat(unit * base * (0.75 + 0.25 * glow)) * (r.z > -0.2 ? 1 : 0.8)
                HologramLabel.glow(at: point, radius: radius, color: color(tint), strength: Double(0.34 * glow * focus),
                                   context: context)
            }
        }

        // The points, a few dozen fills for thousands of dots.
        dots.fill(context, palette: palette)

        // The scan line itself.
        if let scanY {
            let (point, _) = camera.project([0, scanY, 0])
            HologramLabel.scan(at: point, half: CGFloat(unit * 120), context: context)
        }

        // Leader lines from the labels to the parts, to the side that faces the viewer.
        for region in BrainRegion.allCases {
            guard let anchors = model.anchors[region] else { continue }
            let projected = anchors.map { camera.project($0) }
            guard let nearest = projected.max(by: { $0.1.z < $1.1.z }) else { continue }
            let (target, r) = nearest
            let a = activations[region.rawValue]
            let active = a > 0 || region == .amygdala
            let chosen = frame.selected == region
            let tint = color(region == .amygdala ? regionColor[0] : region.rgb)
            let opacity = (chosen ? 0.9 : active ? 0.5 : 0.22) * (frame.selected == nil || chosen ? 1 : 0.4)
            HologramLabel.line(from: slot(region, in: size), in: size, to: target, behind: r.z < -0.15,
                               color: active ? tint : .gray, opacity: opacity, chosen: chosen, context: context)
        }
    }
}
