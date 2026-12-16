import SwiftUI
import simd

/**
 Fysisk aktivitet's circulation as a hologram, first on Aktivitet: a see-through chest in the grey of the avatar on Hem,
 turning slowly, with the heart, the lungs and the great vessels. The heart beats at the resting pulse and glows as the
 day's pulse minutes add up; the lungs breathe at the breathing rate and fill to the oxygen saturation; blood runs out
 through the arteries in surges and back through the veins. Labels on the right point at the heart, from the ceiling
 (today's highest pulse) through the pulse minutes and HRV to the floor (the resting pulse); those on the left at the
 lungs: the breathing rate, VO₂ max and the oxygen saturation. It turns only by itself or to a part chosen on its label,
 so a scroll that starts on it always scrolls.
 */
struct HeartHologram: View {
    /// What each label says.
    let values: [CirculationMeasure: CirculationValue]
    let vitals: CirculationVitals
    @Binding var selected: CirculationMeasure?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = HologramSpin(yaw: -0.35)
    @State private var onScreen = true

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : 1.0 / 40, paused: !onScreen)) { timeline in
                let date = timeline.date
                let frame = HeartFrame(yaw: spin.value(at: date, auto: selected == nil && !reduceMotion),
                                       time: date.timeIntervalSinceReferenceDate, vitals: vitals,
                                       measured: Set(values.filter(\.value.measured).keys),
                                       selected: selected, moves: !reduceMotion)
                Canvas(rendersAsynchronously: true) { context, size in
                    HeartRenderer.draw(context, size: size, frame: frame)
                }
                .overlay {
                    ForEach(CirculationMeasure.allCases) { measure in
                        let slot = HeartRenderer.slot(measure, in: size)
                        let left = slot.minX < size.width / 2
                        label(measure, alignment: left ? .leading : .trailing)
                            .frame(width: slot.width, height: slot.height, alignment: left ? .leading : .trailing)
                            .position(x: slot.midX, y: slot.midY)
                    }
                }
            }
        }
        .onScreen($onScreen)
        .onAppear {
            if let selected { spin.set(selected.organ.yaw, at: Date()) }
        }
        .onChange(of: selected) { _, measure in
            let now = Date()
            if let measure {
                spin.turn(to: measure.organ.yaw, at: now, auto: !reduceMotion)
            } else {
                spin.hold(at: now, auto: false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Hjärtat och lungorna med dagens värden")
    }

    private func label(_ measure: CirculationMeasure, alignment: HorizontalAlignment) -> some View {
        let value = values[measure]
        let chosen = selected == measure
        return HologramTag(title: measure.title, status: value?.status ?? "—",
                           color: HologramPalette.color(measure.organ.rgb), active: value?.measured ?? false,
                           chosen: chosen, done: value?.done ?? false, alignment: alignment) {
            withAnimation(.easeInOut(duration: 0.25)) { selected = chosen ? nil : measure }
        }
        .accessibilityLabel("\(measure.title): \(value?.measured == true ? value!.status : "ingen mätning")")
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "sv_SE")))
    }
}

/// What one label says: its value, coloured once there is a measurement and glowing once a goal is reached.
struct CirculationValue: Equatable {
    var status: String
    var measured: Bool
    var done = false
}

/// The body's own rhythm in the hologram.
struct CirculationVitals: Equatable {
    /// Today's pulse minutes against the goal: 0, 1 at the goal, more past it.
    var pulseShare: Double?
    /// Beats a minute; the heart beats at it.
    var restingPulse: Double?
    /// Breaths a minute; the lungs breathe at it.
    var breathing: Double?
    /// The oxygen saturation, 0 to 1; the lungs fill to it.
    var oxygen: Double?
}

struct HeartFrame {
    var yaw: Float
    var pitch: Float = 0.1
    var time: Double
    var vitals: CirculationVitals
    /// The labels with a value, whose lines are coloured.
    var measured: Set<CirculationMeasure>
    var selected: CirculationMeasure?
    var moves = true

    /// Beats a second: the resting pulse, or a calm 66 a minute without one.
    var beatRate: Double { min(max(vitals.restingPulse ?? 66, 36), 110) / 60 }
    /// Breaths a second: the breathing rate, or twelve a minute without one.
    var breathRate: Double { min(max(vitals.breathing ?? 12, 6), 30) / 60 }
}

enum HeartRenderer {
    static let distance: Float = 1.65

    /// The heart's labels on the right, the lungs' on the left, each at its height.
    static func slot(_ measure: CirculationMeasure, in size: CGSize) -> CGRect {
        HologramLabel.slot(left: measure.organ == .lungs, at: CGFloat(measure.height), in: size)
    }

    /// The ventricles squeeze over the first third of each beat.
    static func squeeze(_ time: Double, rate: Double) -> Float {
        let phase = (time * rate).truncatingRemainder(dividingBy: 1)
        return phase < 0.32 ? Float(sin(.pi * phase / 0.32)) : 0
    }

    static func draw(_ context: GraphicsContext, size: CGSize, frame: HeartFrame) {
        let model = HeartModel.shared
        let camera = HologramCamera(size: size, top: HeartModel.top, bottom: HeartModel.bottom, distance: distance,
                                    yaw: frame.yaw, pitch: frame.pitch, fill: 0.92)
        let unit = Float(size.height) / 420
        let time = frame.time
        let light = simd_normalize(SIMD3<Float>(-0.45, 0.65, 0.62))
        let vitals = frame.vitals
        let beatRate = frame.beatRate
        // How lit each part is: the heart by the pulse minutes, the lungs once they have a measurement, the vessels
        // always, so the blood is seen moving.
        let breathed: Float = vitals.breathing != nil || vitals.oxygen != nil ? 1 : 0
        let lit: [Float] = [Float(min(max(vitals.pulseShare ?? 0, 0), 1)), breathed, 0.7, 0.7]
        let squeeze = frame.moves ? squeeze(time, rate: beatRate) : 0
        let beatPhase = Float((time * beatRate).truncatingRemainder(dividingBy: 1))
        let breath = frame.moves ? Float(0.5 - 0.5 * cos(time * frame.breathRate * 2 * .pi)) : 0.5
        let accent = HologramPalette.accent, grey = HologramPalette.grey
        let bone = SIMD3<Float>(0.42, 0.42, 0.47)
        // Grey skin, magenta edge, bone, then each region from its pale to its own colour.
        let palette: [SIMD3<Float>] = [grey, accent, bone] + CirculationRegion.allCases.flatMap { region in
            [simd_mix(SIMD3<Float>(0.62, 0.6, 0.66), region.rgb, SIMD3(repeating: 0.35)), region.rgb]
        }
        func pale(_ region: CirculationRegion) -> Int { 3 + region.rawValue * 2 }
        func full(_ region: CirculationRegion) -> Int { 4 + region.rawValue * 2 }
        func focus(_ region: CirculationRegion?) -> Float {
            guard let chosen = frame.selected?.organ else { return 1 }
            return region == chosen ? 1.35 : 0.4
        }
        // The heart squeezes towards its middle; each lung swells from its own middle as it breathes in.
        func beat(_ p: SIMD3<Float>) -> SIMD3<Float> {
            HeartModel.heartCenter + (p - HeartModel.heartCenter) * (1 - 0.075 * squeeze)
        }
        func breathe(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let lung = HeartModel.lungs[p.x < 0 ? 0 : 1]
            var q = lung.center + (p - lung.center) * SIMD3(1 + 0.05 * breath, 1 + 0.035 * breath, 1 + 0.05 * breath)
            q.y -= 0.008 * breath
            return q
        }

        /// Vessels fade out up the neck and down the arms, where the chest ends.
        func fade(_ y: Float) -> Float {
            y > 1.46 ? max((1.56 - y) / 0.1, 0) : y < 1.17 ? max((y - HeartModel.bottom) / 0.19, 0.25) : 1
        }

        var dots = DotBatch(unit: unit)
        // The lungs fill from the base to the oxygen saturation.
        let fill = Float(min(max(vitals.oxygen ?? 0, 0), 1))
        for point in model.points {
            switch point.kind {
            case .skin:
                let (screen, _) = camera.project(point.position)
                let normal = camera.rotate(point.normal)
                let rim = pow(1 - abs(normal.z), 3)
                let lambert = max(simd_dot(normal, light), 0)
                var alpha = 0.05 + 0.3 * pow(lambert, 1.3) * (normal.z > 0 ? 1 : 0.2) + rim * 0.38
                if point.position.y > 1.5 { alpha *= max((HeartModel.top - point.position.y) / 0.06, 0) }
                if point.position.y < 1.1 { alpha *= max((point.position.y - HeartModel.bottom) / 0.12, 0) }
                dots.add(screen, color: rim > 0.42 ? 1 : 0, alpha: alpha, size: 0)
            case .bone:
                let (screen, r) = camera.project(point.position)
                let depth = 0.45 + 0.55 * min(max((r.z + 0.12) / 0.24, 0), 1)
                dots.add(screen, color: 2, alpha: (0.1 + 0.2 * point.phase) * depth * (frame.selected == nil ? 1 : 0.5),
                         size: 0)
            case .lung:
                let (screen, r) = camera.project(breathe(point.position))
                let normal = camera.rotate(point.normal)
                let depth = 0.5 + 0.5 * min(max((r.z + 0.1) / 0.2, 0), 1)
                let filled = point.phase <= fill
                let rim = pow(1 - abs(normal.z), 2)
                let alpha = (filled ? 0.34 + 0.36 * rim : 0.06 + 0.14 * rim) * depth
                dots.add(screen, color: filled ? full(.lungs) : pale(.lungs), alpha: alpha * focus(.lungs), size: 1)
            case .airway:
                let (screen, _) = camera.project(breathe(point.position))
                // The windpipe's rings fainter than the fine airways, so it does not take over the middle.
                var alpha = point.normal == .zero ? (0.25 + 0.4 * point.phase) * (0.6 + 0.4 * fill)
                    : 0.1 + 0.16 * pow(1 - abs(camera.rotate(point.normal).z), 2) + 0.06 * fill
                if point.position.y > 1.46 { alpha *= max((1.56 - point.position.y) / 0.1, 0) }
                dots.add(screen, color: fill > 0 ? full(.lungs) : pale(.lungs), alpha: alpha * focus(.lungs),
                         size: point.phase > 0.7 ? 2 : 1)
            case .heart, .coronary:
                let a = lit[CirculationRegion.heart.rawValue]
                let (screen, r) = camera.project(beat(point.position))
                let normal = camera.rotate(point.normal)
                let lambert = point.normal == .zero ? 0.8 : 0.45 + 0.55 * max(simd_dot(normal, light), 0)
                let depth = 0.55 + 0.45 * min(max((r.z + 0.06) / 0.12, 0), 1)
                var alpha = (0.18 + 0.32 * point.phase) * lambert * depth * (0.75 + 0.6 * a) + 0.25 * squeeze * a
                if point.kind == .coronary { alpha = 0.5 + 0.4 * a }
                dots.add(screen, color: a > 0 ? full(.heart) : pale(.heart), alpha: min(alpha * focus(.heart), 1),
                         size: point.kind == .coronary ? 2 : 1)
            case .vessel:
                guard let region = point.region else { continue }
                let a = lit[region.rawValue]
                let (screen, r) = camera.project(point.position)
                let normal = camera.rotate(point.normal)
                let rim = pow(1 - abs(normal.z), 2)
                let depth = 0.55 + 0.45 * min(max((r.z + 0.1) / 0.2, 0), 1)
                var alpha = (0.14 + 0.3 * rim) * depth * (0.7 + 0.8 * a)
                alpha *= fade(point.position.y)
                dots.add(screen, color: a > 0 ? full(region) : pale(region), alpha: min(alpha * focus(region), 1), size: 0)
            }
        }

        // Blood along the vessels: out through the arteries in a surge after each beat, back through the veins
        // steadily.
        for (index, vessel) in HeartModel.vessels.enumerated() {
            let a = lit[vessel.region.rawValue]
            let count = Int(vessel.length / 0.011 * Float(0.35 + 0.65 * Double(a)))
            let speed: Float = vessel.region == .arteries ? 0.09 : 0.05
            let surge = vessel.region == .arteries ? 1 + 2.2 * squeeze : 1
            for k in 0..<count {
                let seed = Float(k) / Float(max(count, 1)) + Float(index) * 0.137
                // The surge moves the whole column a little further on each beat.
                let travel = Float(time) * speed / vessel.length + (vessel.region == .arteries
                    ? Float(floor(time * beatRate)) * 0.04 / vessel.length + (1 - pow(1 - beatPhase, 2)) * 0.04 / vessel.length
                    : 0)
                let t = (seed + (frame.moves ? travel : 0)).truncatingRemainder(dividingBy: 1)
                let position = vessel.point(t)
                let (screen, _) = camera.project(position)
                let alpha = (0.35 + 0.55 * a) * min(surge, 1.6) / 1.2 * focus(vessel.region) * fade(position.y)
                dots.add(screen, color: a > 0 ? full(vessel.region) : pale(vessel.region), alpha: min(alpha, 1),
                         size: vessel.radius > 0.008 ? 3 : 2)
            }
        }

        // The glow of the heart, brighter with the pulse minutes, and a wave out of it with each beat once it has some.
        let heartA = lit[CirculationRegion.heart.rawValue]
        let (heart, _) = camera.project(HeartModel.heartCenter)
        let heartColor = HologramPalette.color(CirculationRegion.heart.rgb)
        HologramLabel.glow(at: heart, radius: CGFloat(unit * (30 + 10 * squeeze)), color: heartColor,
                           strength: Double(0.12 + 0.3 * heartA * (0.6 + 0.4 * squeeze)) * Double(min(focus(.heart), 1)),
                           context: context)
        if heartA > 0, frame.moves, beatPhase < 0.7 {
            let radius = CGFloat(unit * (22 + 70 * beatPhase))
            let ring = Path(ellipseIn: CGRect(x: heart.x - radius, y: heart.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(ring, with: .color(heartColor.opacity(Double(0.45 * heartA * (1 - beatPhase / 0.7)))),
                           lineWidth: 1.2)
        }
        let lungsA = lit[CirculationRegion.lungs.rawValue]
        // The level the lungs are filled to, as a glowing surface across each, while it is below their tops.
        if fill > 0.02 && fill / 0.9 < 0.92 {
            var level = Path()
            for lung in HeartModel.lungs {
                let low = lung.center.y - lung.radii.y * 0.78
                let y = low + (fill / 0.9) * lung.radii.y * 1.78
                let across = max(1 - pow((y - lung.center.y) / lung.radii.y, 2), 0).squareRoot()
                for step in 0..<48 {
                    let angle = Float(step) / 48 * 2 * .pi
                    let p = SIMD3<Float>(lung.center.x + cos(angle) * lung.radii.x * across * 0.92, y,
                                         lung.center.z + sin(angle) * lung.radii.z * across * 0.92)
                    if HeartModel.mediastinum.contains(where: { $0.contains(p) }) { continue }
                    let (point, _) = camera.project(breathe(p))
                    let radius = CGFloat(0.9 * unit)
                    level.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                }
            }
            context.fill(level, with: .color(HologramPalette.color(CirculationRegion.lungs.rgb)
                .opacity(0.75 * Double(min(focus(.lungs), 1)))))
        }
        if lungsA > 0 {
            for lung in HeartModel.lungs {
                let (point, _) = camera.project(lung.center)
                HologramLabel.glow(at: point, radius: CGFloat(unit * 46), color: HologramPalette.color(CirculationRegion.lungs.rgb),
                                   strength: Double(0.1 * lungsA * (0.7 + 0.3 * breath)) * Double(min(focus(.lungs), 1)),
                                   context: context)
            }
        }

        dots.fill(context, palette: palette)

        for measure in CirculationMeasure.allCases {
            let (target, r) = anchor(measure, camera: camera, beat: beat, breathe: breathe)
            let measured = frame.measured.contains(measure)
            let chosen = frame.selected == measure
            let opacity = (chosen ? 0.9 : measured ? 0.45 : 0.2) * (frame.selected == nil || chosen ? 1 : 0.35)
            HologramLabel.line(from: slot(measure, in: size), in: size, to: target, behind: r.z < -0.02,
                               color: measured ? HologramPalette.color(measure.organ.rgb) : .gray, opacity: opacity,
                               chosen: chosen, context: context)
        }
    }

    /// Where a label points, moving with the beat or the breath: for the lungs, the side nearer the viewer.
    private static func anchor(_ measure: CirculationMeasure, camera: HologramCamera,
                               beat: (SIMD3<Float>) -> SIMD3<Float>,
                               breathe: (SIMD3<Float>) -> SIMD3<Float>) -> (CGPoint, SIMD3<Float>) {
        let moved = measure.anchors.map { measure.organ == .heart ? beat($0) : breathe($0) }
        let projected = moved.map { camera.project($0) }
        return projected.max { $0.1.z < $1.1.z } ?? camera.project(HeartModel.heartCenter)
    }
}
