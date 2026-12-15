import SwiftUI
import simd

/**
 Fysisk aktivitet's body as a hologram, first on Aktivitet: the grey figure from Hem, see-through, walking in place on a
 turning platform. Each of the day's goals lights a part as it fills: the heart beats for Pulsminuter, the arms,
 shoulders and chest glow for Träning, sparks rise in the middle for Energi, the legs light for Steg and the track round
 the feet fills a lap for Distans. Drag to turn it; a tap on a label turns to that part.
 */
struct BodyHologram: View {
    /// Each goal's share of today: 1 at the goal, more past it; nil where nothing was measured.
    let progress: [BodyRegion: Double]
    @Binding var selected: BodyRegion?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = HologramSpin(yaw: 0.45)
    @State private var dragFrom: Float?
    @State private var onScreen = true

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : 1.0 / 40, paused: !onScreen)) { timeline in
                let date = timeline.date
                let frame = BodyFrame(yaw: spin.value(at: date, auto: autoTurns),
                                      time: date.timeIntervalSinceReferenceDate,
                                      progress: progress, selected: selected, moves: !reduceMotion)
                Canvas(rendersAsynchronously: true) { context, size in
                    BodyRenderer.draw(context, size: size, frame: frame)
                }
                .overlay {
                    ForEach(BodyRegion.allCases) { region in
                        let slot = BodyRenderer.slot(region, in: size)
                        let left = slot.minX < size.width / 2
                        label(region, alignment: left ? .leading : .trailing)
                            .frame(width: slot.width, height: slot.height, alignment: left ? .leading : .trailing)
                            .position(x: slot.midX, y: slot.midY)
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
        .accessibilityLabel("Kroppen med dagens fem mål")
    }

    private var autoTurns: Bool { selected == nil && dragFrom == nil && !reduceMotion }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let now = Date()
                if dragFrom == nil { dragFrom = spin.value(at: now, auto: autoTurns) }
                spin.set(dragFrom! + Float(value.translation.width) * 0.012, at: now)
            }
            .onEnded { _ in
                spin.hold(at: Date(), auto: false)
                dragFrom = nil
            }
    }

    private func label(_ region: BodyRegion, alignment: HorizontalAlignment) -> some View {
        let share = progress[region]
        let chosen = selected == region
        return HologramTag(title: region.title, status: BodyRenderer.status(share),
                           color: HologramPalette.color(region.rgb), active: (share ?? 0) > 0, chosen: chosen,
                           done: (share ?? 0) >= 1, alignment: alignment) {
            withAnimation(.easeInOut(duration: 0.25)) { selected = chosen ? nil : region }
        }
        .accessibilityLabel("\(region.title): \(BodyRenderer.status(share))")
    }
}

struct BodyFrame {
    var yaw: Float
    var pitch: Float = 0.12
    var time: Double
    var progress: [BodyRegion: Double]
    var selected: BodyRegion?
    var moves = true
}

enum BodyRenderer {
    static let distance: Float = 4.6

    static func status(_ share: Double?) -> String {
        guard let share else { return "Ingen mätning" }
        let percent = Int((share * 100).rounded())
        return share >= 1 ? "Klart · \(percent) %" : "\(percent) %"
    }

    /// Pulsminuter, Träning and Energi on the left, by the chest, arms and middle; Steg and Distans on the right, by the
    /// legs and the floor.
    static func slot(_ region: BodyRegion, in size: CGSize) -> CGRect {
        switch region {
        case .pulse: HologramLabel.slot(left: true, at: 0.20, in: size)
        case .training: HologramLabel.slot(left: true, at: 0.38, in: size)
        case .energy: HologramLabel.slot(left: true, at: 0.55, in: size)
        case .steps: HologramLabel.slot(left: false, at: 0.62, in: size)
        case .distance: HologramLabel.slot(left: false, at: 0.86, in: size)
        }
    }

    static func draw(_ context: GraphicsContext, size: CGSize, frame: BodyFrame) {
        let model = BodyModel.shared
        let camera = HologramCamera(size: size, top: BodyModel.top, bottom: BodyModel.frameBottom, distance: distance,
                                    yaw: frame.yaw, pitch: frame.pitch, fill: 0.94)
        let unit = Float(size.height) / 420
        let time = frame.time
        let light = simd_normalize(SIMD3<Float>(-0.45, 0.65, 0.62))
        let lit = BodyRegion.allCases.map { Float(min(max(frame.progress[$0] ?? 0, 0), 1)) }
        let stride = frame.moves ? Float((time * 0.8).truncatingRemainder(dividingBy: 1)) : 0
        let pose = BodyModel.pose(stride, amount: frame.moves ? 1 : 0)
        // A beat a little faster than rest: a sharp rise and a soft fall.
        let beat = frame.moves ? Float(pow(max(0, sin(time * 2 * .pi * 1.2)), 6)) : 0
        let sweep = frame.moves ? time.truncatingRemainder(dividingBy: 4.8) / 3.4 : 2
        let scanY: Float? = sweep <= 1 ? BodyModel.top - Float(sweep) * (BodyModel.top + 0.02) : nil
        let accent = HologramPalette.accent, grey = HologramPalette.grey
        let palette: [SIMD3<Float>] = [grey, accent] + BodyRegion.allCases.map { region in
            simd_mix(grey, region.rgb, SIMD3(repeating: max(lit[region.rawValue], 0.0)))
        }
        func transform(_ point: SIMD3<Float>, _ segment: BodyModel.Segment) -> SIMD3<Float> {
            guard let carried = pose[segment] else { return point }
            return carried.matrix * point + carried.shift
        }
        func focus(_ region: BodyRegion?) -> Float {
            guard let chosen = frame.selected else { return 1 }
            return region == chosen ? 1.4 : 0.45
        }

        var dots = DotBatch(unit: unit)
        // The day's distance as a lap: the lit part of the track, its head running ahead.
        let lap = lit[BodyRegion.distance.rawValue]
        for point in model.points {
            let regionLit = point.region.map { lit[$0.rawValue] } ?? 0
            switch point.kind {
            case .skin:
                let position = transform(point.position, point.segment)
                let (screen, _) = camera.project(position)
                let normal = camera.rotate(pose[point.segment].map { $0.matrix * point.normal } ?? point.normal)
                let facing = normal.z
                let rim = pow(1 - abs(facing), 3)
                let lambert = max(simd_dot(normal, light), 0)
                let near: Float = scanY.map { abs(position.y - $0) < 0.02 ? 1 : 0 } ?? 0
                var alpha = 0.07 + 0.4 * pow(lambert, 1.3) * (facing > 0 ? 1 : 0.22) + rim * 0.4 + near * 0.4
                var color = rim > 0.42 || near > 0 ? 1 : 0
                if let region = point.region, regionLit > 0 {
                    color = 2 + region.rawValue
                    alpha = alpha * (1 + 0.9 * regionLit) + 0.06 * regionLit
                }
                if frame.selected != nil { alpha *= point.region == frame.selected ? 1.3 : 0.55 }
                dots.add(screen, color: color, alpha: min(alpha, 1), size: 0)
            case .heart:
                let swell = BodyModel.heart + (point.position - BodyModel.heart) * (1 + 0.22 * beat * max(regionLit, 0.3))
                let (screen, _) = camera.project(transform(swell, .torso))
                let alpha = (0.22 + 0.6 * regionLit * (0.65 + 0.35 * beat)) * (0.6 + 0.4 * point.phase)
                dots.add(screen, color: 2 + BodyRegion.pulse.rawValue, alpha: min(alpha * focus(.pulse), 1),
                         size: regionLit > 0 ? 3 : 2)
            case .ember:
                guard regionLit > 0 else { continue }
                let rise = frame.moves ? Float((Double(point.phase) + time * 0.32).truncatingRemainder(dividingBy: 1)) : point.phase
                var position = point.position
                position.y += rise * 0.24 - 0.06
                position.x *= 1 - rise * 0.5
                let (screen, _) = camera.project(transform(position, .torso))
                let alpha = regionLit * (1 - rise) * 0.95 * focus(.energy)
                dots.add(screen, color: 2 + BodyRegion.energy.rawValue, alpha: min(alpha, 1), size: 2)
            case .track:
                let (screen, r) = camera.project(point.position)
                let done = point.phase <= lap
                let head = lap > 0 && abs(point.phase - lap) < 0.012
                let depth = 0.6 + 0.4 * min(max((r.z + 0.6) / 1.2, 0), 1)
                let alpha: Float = head ? 1 : done ? 0.75 * depth : 0.16 * depth
                dots.add(screen, color: done ? 2 + BodyRegion.distance.rawValue : 0,
                         alpha: min(alpha * focus(.distance), 1), size: head ? 3 : done ? 2 : 1)
            }
        }

        // A projector's rings on the floor, turning with the figure.
        var rings = Path()
        for ring: Float in [0.72, 0.86] {
            for step in 0..<90 where step % 3 != 0 || ring > 0.8 {
                let angle = Float(step) / 90 * 2 * .pi
                let (point, _) = camera.project([cos(angle) * ring, -0.01, sin(angle) * ring])
                let radius = CGFloat(0.8 * unit)
                rings.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            }
        }
        context.fill(rings, with: .color(HologramPalette.color(accent).opacity(0.25)))

        // Glows behind the lit parts, where each label points.
        for region in BodyRegion.allCases {
            let a = lit[region.rawValue]
            let (target, r) = anchor(region, lap: lap, transform: transform, camera: camera)
            let strength = Double(a) * (region == .pulse ? 0.3 + 0.25 * Double(beat) : 0.26)
                * Double(min(focus(region), 1))
            if strength > 0.01 {
                let base: Float = region == .steps ? 20 : region == .distance ? 14 : 24
                let radius = CGFloat(unit * base * (region == .pulse ? 1 + 0.25 * beat : 1)) * (r.z > -0.1 ? 1 : 0.8)
                HologramLabel.glow(at: target, radius: radius, color: HologramPalette.color(region.rgb),
                                   strength: strength, context: context)
            }
        }

        dots.fill(context, palette: palette)

        if let scanY {
            let (point, _) = camera.project([0, scanY, 0])
            HologramLabel.scan(at: point, half: CGFloat(unit * 110), context: context)
        }

        for region in BodyRegion.allCases {
            let (target, r) = anchor(region, lap: lap, transform: transform, camera: camera)
            let a = lit[region.rawValue]
            let chosen = frame.selected == region
            let opacity = (chosen ? 0.9 : a > 0 ? 0.5 : 0.22) * (frame.selected == nil || chosen ? 1 : 0.4)
            HologramLabel.line(from: slot(region, in: size), in: size, to: target, behind: r.z < -0.1,
                               color: a > 0 ? HologramPalette.color(region.rgb) : .gray, opacity: opacity,
                               chosen: chosen, context: context)
        }
    }

    /// Where a region's label points: the heart, the nearer upper arm, the middle, the nearer calf, or the head of the
    /// day's lap on the track.
    private static func anchor(_ region: BodyRegion, lap: Float,
                               transform: (SIMD3<Float>, BodyModel.Segment) -> SIMD3<Float>,
                               camera: HologramCamera) -> (CGPoint, SIMD3<Float>) {
        func nearer(_ a: (SIMD3<Float>, BodyModel.Segment), _ b: (SIMD3<Float>, BodyModel.Segment)) -> (CGPoint, SIMD3<Float>) {
            let first = camera.project(transform(a.0, a.1)), second = camera.project(transform(b.0, b.1))
            return first.1.z >= second.1.z ? first : second
        }
        switch region {
        case .pulse: return camera.project(transform(BodyModel.heart, .torso))
        case .training: return nearer(([0.215, 1.27, 0.02], .upperArmLeft), ([-0.215, 1.27, 0.02], .upperArmRight))
        case .energy: return camera.project(transform(BodyModel.core + [0, 0.05, 0.06], .torso))
        case .steps: return nearer(([0.09, 0.32, 0.03], .calfLeft), ([-0.09, 0.32, 0.03], .calfRight))
        case .distance:
            let angle = max(lap, 0.04) * 2 * .pi - .pi / 2
            return camera.project([cos(angle) * BodyModel.trackRadius, 0, sin(angle) * BodyModel.trackRadius])
        }
    }
}
