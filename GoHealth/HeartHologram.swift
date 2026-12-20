import SwiftUI
import simd

/**
 Fysisk aktivitet's heart and lungs as a hologram, first on Aktivitet: fine dots, see-through, as the brain on
 Återhämtning, in a chest in the grey of the avatar on Hem. The heart beats at the resting pulse and glows as
 the day's pulse minutes add up; the lungs breathe softly at the breathing rate and fill to the oxygen saturation. Labels
 on the right point at the heart, from the ceiling (today's highest pulse) through the pulse minutes and HRV to the floor
 (the resting pulse); those on the left at the lungs: the breathing rate, VO₂ max and the oxygen saturation. It stands
 still until a label is chosen: then it turns to that part, in the middle and closer, and back when the label is tapped
 again. A scroll that starts on it always scrolls.
 */
struct HeartHologram: View {
    /// What each label says.
    let values: [CirculationMeasure: CirculationValue]
    let vitals: CirculationVitals
    @Binding var selected: CirculationMeasure?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false
    /// How wide each label is, so its line starts at its edge.
    @State private var widths: [CirculationMeasure: CGFloat] = [:]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let pose = selected?.pose ?? HeartModel.resting
            HeartLayers(pose: pose, vitals: vitals, measured: Set(values.filter(\.value.measured).keys), selected: selected,
                        widths: widths, moves: !reduceMotion, runs: onScreen && !reduceMotion)
                .animation(reduceMotion ? nil : HologramPose.turn, value: pose)
            ForEach(CirculationMeasure.allCases) { measure in
                let slot = HeartRenderer.slot(measure, in: size)
                let left = slot.minX < size.width / 2
                label(measure, alignment: left ? .leading : .trailing)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[measure] = $0 }
                    .frame(width: slot.width, height: slot.height, alignment: left ? .leading : .trailing)
                    .position(x: slot.midX, y: slot.midY)
            }
        }
        .onScreen($onScreen)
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
        .accessibilityLabel("\(measure.spoken): \(value?.measured == true ? value!.status : "ingen mätning")")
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

/// The hologram's two layers, with the camera's way from one pose to the next.
private struct HeartLayers: View, Animatable {
    var pose: HologramPose
    let vitals: CirculationVitals
    /// The labels with a value, whose lines are coloured.
    let measured: Set<CirculationMeasure>
    let selected: CirculationMeasure?
    let widths: [CirculationMeasure: CGFloat]
    /// Whether the heart beats and the lungs breathe: not with Reduce Motion.
    let moves: Bool
    /// Whether they do so now: not while the hologram is out of sight.
    let runs: Bool
    @State private var cache = HologramCache<HeartPicture.Key, HeartPicture>()

    nonisolated var animatableData: HologramPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        let cache = cache, pose = pose, vitals = vitals, measured = measured, selected = selected, widths = widths, moves = moves
        func picture(_ size: CGSize) -> HeartPicture {
            let key = HeartPicture.Key(size: size, pose: pose, vitals: vitals, selected: selected)
            return cache.picture(key) { HeartRenderer.picture(key) }
        }
        return ZStack {
            Canvas(rendersAsynchronously: true) { context, size in
                context.fill(picture(size).still)
            }
            // Thirty frames a second are enough for a heartbeat.
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !runs)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                Canvas(rendersAsynchronously: true) { context, size in
                    HeartRenderer.draw(context, picture(size), measured: measured, widths: widths, time: moves ? time : nil)
                }
            }
        }
    }
}

/// The chest from one pose: everything that is the same from frame to frame.
struct HeartPicture {
    struct Key: Equatable {
        var size: CGSize
        var pose: HologramPose
        var vitals: CirculationVitals
        var selected: CirculationMeasure?
    }

    let key: Key
    let camera: HologramCamera
    /// The skin, the bones and the vessels.
    let still: [HologramFill]
    /// The lungs with their airways, as they are when breathed out.
    let lungs: [HologramFill]
    /// The heart at rest.
    let heart: [HologramFill]
}

enum HeartRenderer {
    static let distance: Float = 1.65
    private static let light = simd_normalize(SIMD3<Float>(-0.45, 0.65, 0.62))
    /// Grey skin, magenta edge, bone, the heart, the lungs, lung above the oxygen level, arteries and veins.
    private enum Tint: Int { case skin, edge, bone, heart, lung, empty, artery, vein }
    private static let palette: [SIMD3<Float>] = [
        HologramPalette.grey, HologramPalette.accent, [0.42, 0.42, 0.47], CirculationOrgan.heart.rgb, CirculationOrgan.lungs.rgb,
        [0.62, 0.45, 0.57], [0.84, 0.40, 0.16], [0.16, 0.40, 0.80],
    ]

    /// The heart's labels on the right, the lungs' on the left, each at its height.
    static func slot(_ measure: CirculationMeasure, in size: CGSize) -> CGRect {
        HologramLabel.slot(left: measure.organ == .lungs, at: CGFloat(measure.height), in: size)
    }

    /// The ventricles squeeze over the first third of each beat.
    static func squeeze(_ time: Double, rate: Double) -> Float {
        let phase = (time * rate).truncatingRemainder(dividingBy: 1)
        return phase < 0.36 ? Float(pow(sin(.pi * phase / 0.36), 1.5)) : 0
    }

    /// How full of air the lungs are, 0 to 1: in over two fifths of each breath, out a little slower, then a short rest,
    /// all without a sudden turn.
    static func breath(_ time: Double, rate: Double) -> Float {
        let phase = (time * rate).truncatingRemainder(dividingBy: 1)
        func ease(_ t: Double) -> Double { 0.5 - 0.5 * cos(.pi * t) }
        return Float(phase < 0.42 ? ease(phase / 0.42) : phase < 0.92 ? 1 - ease((phase - 0.42) / 0.5) : 0)
    }

    /// Today's pulse minutes light the heart.
    private static func lit(_ vitals: CirculationVitals) -> Float { Float(min(max(vitals.pulseShare ?? 0, 0), 1)) }

    /// A chosen organ stands out and the rest steps back.
    private static func focus(_ organ: CirculationOrgan, _ selected: CirculationMeasure?) -> Float {
        guard let chosen = selected?.organ else { return 1 }
        return organ == chosen ? 1.3 : 0.4
    }

    static func camera(_ size: CGSize, _ pose: HologramPose) -> HologramCamera {
        HologramCamera(size: size, height: HeartModel.height, distance: distance, pose: pose, pitch: 0.06, fill: 1)
    }

    // MARK: Once for each pose

    static func picture(_ key: HeartPicture.Key) -> HeartPicture {
        let camera = camera(key.size, key.pose), model = HeartModel.shared
        let unit = Float(key.size.height) / 300
        let heartFocus = focus(.heart, key.selected), lungFocus = focus(.lungs, key.selected)
        // The heart's surface hides the far side of the heart and what is behind it, so its outline is clear.
        let scale = camera.scale(at: 0)
        var front = DepthMap(size: key.size, cell: CGFloat(HeartModel.heartSpacing * scale))
        for point in model[.heart] where camera.rotate(point.normal).z > 0 {
            let (screen, r) = camera.project(point.position)
            front.cover(screen, r.z)
        }
        let batch = DotBatch(colors: palette.count, unit: unit, zoom: key.pose.zoom)
        var still = batch, lungs = batch, heart = batch

        /// Adds the dots of one kind, each with the strength `shade` gives it from its turned normal and its depth.
        func add(_ kind: HeartModel.Kind, to batch: inout DotBatch, behindHeart: Float,
                 _ shade: (HeartModel.Point, SIMD3<Float>, Float) -> (tint: Tint, alpha: Float, size: Int)) {
            for point in model[kind] {
                let (screen, r) = camera.project(point.position)
                let visible = camera.visibility(screen)
                guard visible > 0 else { continue }
                var (tint, alpha, size) = shade(point, camera.rotate(point.normal), r.z)
                if front.hides(screen, r.z, by: 0.006) { alpha *= behindHeart }
                batch.add(screen, color: tint.rawValue, alpha: min(alpha, 1) * visible, size: size)
            }
        }
        /// From 0 far behind the middle of the chest to 1 far in front of it.
        func near(_ z: Float, _ depth: Float) -> Float { min(max(z / depth + 0.5, 0), 1) }

        add(.skin, to: &still, behindHeart: 0) { point, normal, _ in
            let rim = pow(1 - abs(normal.z), 3)
            let lambert = max(simd_dot(normal, light), 0)
            var alpha = 0.04 + 0.24 * pow(lambert, 1.3) * (normal.z > 0 ? 1 : 0.2) + rim * 0.38
            let (x, y) = (abs(point.position.x), point.position.y)
            alpha *= min(max((1.50 - y) / 0.05, 0), 1) * min(max((y - 1.06) / 0.10, 0), 1) * min(max((0.275 - x) / 0.04, 0), 1)
            return (rim > 0.42 ? .edge : .skin, alpha, 0)
        }
        add(.bone, to: &still, behindHeart: 0) { point, _, z in
            (.bone, (0.08 + 0.17 * point.shade) * (0.4 + 0.6 * near(z, 0.24)) * (key.selected == nil ? 1 : 0.5)
                * min(max((1.50 - point.position.y) / 0.05, 0), 1), 0)
        }
        for (kind, tint) in [(HeartModel.Kind.artery, Tint.artery), (.vein, .vein), (.pulmonary, .vein)] {
            add(kind, to: &still, behindHeart: 0) { point, normal, z in
                let p = point.position
                let fade = min(max((1.42 - p.y) / 0.06, 0), 1) * min(max((0.074 - abs(p.x)) / 0.03, 0), 1) * min(max((p.y - 1.09) / 0.07, 0), 1)
                let rim = pow(1 - abs(normal.z), 2)
                return (tint, (normal.z > -0.1 ? 0.28 + 0.5 * rim : 0.05) * (0.55 + 0.45 * near(z, 0.14)) * fade * min(heartFocus, 1), 0)
            }
        }

        // The lungs fill from the base to the oxygen saturation; from 95 %, the normal range, they are full.
        let low = HeartModel.lungHeights.lowerBound, high = HeartModel.lungHeights.upperBound
        let level = low + (high - low) * Float(min(max(key.vitals.oxygen ?? 1, 0), 1) / 0.95)
        add(.lung, to: &lungs, behindHeart: 0) { point, normal, z in
            let rim = pow(1 - abs(normal.z), 2)
            let lambert = max(simd_dot(normal, light), 0)
            let filled = point.position.y <= level
            // Fainter towards the middle of the chest, so the great vessels show between the lungs.
            let inner = 1 - 0.6 * min(max((0.05 - abs(point.position.x)) / 0.02, 0), 1)
            let alpha = (normal.z > 0 ? 0.18 + 0.12 * (1 - lambert) + 0.5 * rim : 0.06 + 0.3 * rim) * inner * (filled ? 1 : 0.45)
            return (filled ? .lung : .empty, alpha * (0.65 + 0.35 * near(z, 0.16)) * lungFocus, 1)
        }
        add(.airway, to: &lungs, behindHeart: 0.15) { point, _, _ in
            (.lung, (0.14 + 0.46 * point.shade) * lungFocus, point.shade > 0.6 ? 1 : 0)
        }
        add(.windpipe, to: &lungs, behindHeart: 0) { point, normal, _ in
            let rim = pow(1 - abs(normal.z), 2)
            return (.lung, (normal.z > 0 ? 0.16 + 0.34 * rim : 0.06) * (0.4 + 0.6 * point.shade)
                        * min(max((1.50 - point.position.y) / 0.05, 0), 1) * lungFocus, 0)
        }

        // The heart: its edge and the grooves between its chambers drawn stronger, as the folds of the brain.
        let glow = lit(key.vitals)
        add(.heart, to: &heart, behindHeart: 1) { point, normal, _ in
            guard normal.z > -0.2 else { return (.heart, 0, 0) }
            let rim = pow(1 - abs(normal.z), 2), groove = min((1 - point.shade) * 2.4, 1)
            let lambert = max(simd_dot(normal, light), 0)
            let alpha = 0.13 + 0.30 * (1 - lambert) + 0.26 * rim + 0.42 * groove
            return (.heart, alpha * (0.85 + 0.35 * glow) * heartFocus, groove > 0.45 ? 1 : 0)
        }
        return HeartPicture(key: key, camera: camera, still: still.fills(palette), lungs: lungs.fills(palette), heart: heart.fills(palette))
    }

    // MARK: Frame by frame

    /// What moves, at `time`; nil for a still picture.
    static func draw(_ context: GraphicsContext, _ picture: HeartPicture, measured: Set<CirculationMeasure>,
                     widths: [CirculationMeasure: CGFloat], time: Double?) {
        let (size, vitals, selected) = (picture.key.size, picture.key.vitals, picture.key.selected)
        let camera = picture.camera
        let unit = camera.scale(at: 0) / 900
        // Beats and breaths a second, from the measurements, or a calm 66 and twelve a minute without them.
        let beatRate = min(max(vitals.restingPulse ?? 66, 36), 110) / 60
        let breathRate = min(max(vitals.breathing ?? 12, 6), 30) / 60
        let squeeze = time.map { squeeze($0, rate: beatRate) } ?? 0
        let beatPhase = Float(((time ?? 0) * beatRate).truncatingRemainder(dividingBy: 1))
        let breath = time.map { breath($0, rate: breathRate) } ?? 0.5
        let lit = lit(vitals), heartFocus = Double(min(focus(.heart, selected), 1)), lungFocus = Double(min(focus(.lungs, selected), 1))

        // The heart squeezes towards its base, where the great vessels hold it; the lungs swell out from the middle of
        // the chest and down with the diaphragm, their tops still.
        let beat = CGAffineTransform.scaling(1 - 0.06 * squeeze, 1 - 0.07 * squeeze, about: camera.project(HeartModel.heartBase).0)
        let breathe = CGAffineTransform.scaling(1 + 0.035 * breath, 1 + 0.05 * breath, about: camera.project(HeartModel.lungRoot).0)

        // The glow of the heart, brighter with the pulse minutes, and a wave out of it with each beat once it has some.
        let heart = camera.project(HeartModel.heartCenter).0
        let heartColor = HologramPalette.color(CirculationOrgan.heart.rgb)
        for side: Float in [-1, 1] {
            HologramLabel.glow(at: camera.project([side * 0.078, 1.26, 0]).0.applying(breathe), radius: CGFloat(unit * 96),
                               color: HologramPalette.color(CirculationOrgan.lungs.rgb),
                               strength: 0.10 * Double(0.6 + 0.4 * breath) * lungFocus, context: context)
        }
        HologramLabel.glow(at: heart, radius: CGFloat(unit * (72 + 10 * squeeze)), color: heartColor,
                           strength: Double(0.16 + 0.22 * lit * (0.6 + 0.4 * squeeze)) * heartFocus, context: context)
        if lit > 0, time != nil, beatPhase < 0.7 {
            let radius = CGFloat(unit * (62 + 56 * beatPhase))
            let ring = Path(ellipseIn: CGRect(x: heart.x - radius, y: heart.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(ring, with: .color(heartColor.opacity(Double(0.35 * lit * (1 - beatPhase / 0.7)) * heartFocus)), lineWidth: 1)
        }
        var breathing = context
        breathing.concatenate(breathe)
        breathing.fill(picture.lungs)
        var beating = context
        beating.concatenate(beat)
        beating.fill(picture.heart)

        // From each label to its part, moving with the beat or the breath; a chosen label's alone.
        for measure in CirculationMeasure.allCases where selected == nil || selected == measure {
            let (point, _) = camera.project(measure.anchor)
            let measuredNow = measured.contains(measure), chosen = selected == measure, inHeart = measure.organ == .heart
            var slot = slot(measure, in: size)
            if let width = widths[measure] {
                slot = CGRect(x: inHeart ? slot.maxX - width : slot.minX, y: slot.minY, width: width, height: slot.height)
            }
            HologramLabel.line(from: slot, in: size, to: point.applying(inHeart ? beat : breathe), behind: false,
                               color: measuredNow ? HologramPalette.color(measure.organ.rgb) : .gray,
                               opacity: chosen ? 0.9 : measuredNow ? 0.5 : 0.22, chosen: chosen, context: context)
        }
    }
}

/// How near the closest surface is in each small square of the picture, so that what is behind it can be left out.
struct DepthMap {
    private let cell: CGFloat
    private let columns: Int
    private let rows: Int
    private var depths: [Float]

    init(size: CGSize, cell: CGFloat) {
        self.cell = cell
        columns = max(Int(size.width / cell) + 1, 1)
        rows = max(Int(size.height / cell) + 1, 1)
        depths = Array(repeating: -.infinity, count: columns * rows)
    }

    private func index(_ column: Int, _ row: Int) -> Int? {
        column >= 0 && row >= 0 && column < columns && row < rows ? row * columns + column : nil
    }

    /// The surface at a dot and in the square on each side of it.
    mutating func cover(_ point: CGPoint, _ z: Float) {
        let column = Int((point.x / cell).rounded(.down)), row = Int((point.y / cell).rounded(.down))
        for (x, y) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)] {
            if let index = index(column + x, row + y), depths[index] < z { depths[index] = z }
        }
    }

    /// Whether the surface is more than `margin` in front of the point.
    func hides(_ point: CGPoint, _ z: Float, by margin: Float) -> Bool {
        guard let index = index(Int((point.x / cell).rounded(.down)), Int((point.y / cell).rounded(.down))) else { return false }
        return depths[index] > z + margin
    }
}

private extension CGAffineTransform {
    static func scaling(_ x: Float, _ y: Float, about center: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: CGFloat(x), y: CGFloat(y))
            .translatedBy(x: -center.x, y: -center.y)
    }
}
