import SwiftUI
import simd

/**
 Fysisk aktivitet's heart and lungs as a hologram, first on Aktivitet. The heart beats at the resting pulse and glows as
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
            HeartLayers(pose: selected?.pose ?? HeartModel.resting, focus: HeartFocus(selected?.organ), vitals: vitals,
                        measured: Set(values.filter(\.value.measured).keys), selected: selected, widths: widths,
                        moves: !reduceMotion, runs: onScreen && !reduceMotion)
                .animation(reduceMotion ? nil : HologramPose.turn, value: selected)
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

/// How strongly the heart and the lungs are drawn: the one a label is chosen for stands out and the other steps back.
struct HeartFocus: Equatable {
    var heart = 1.0
    var lungs = 1.0

    init(_ chosen: CirculationOrgan?) {
        if chosen == .lungs { heart = 0.35 }
        if chosen == .heart { lungs = 0.35 }
    }
}

/// The picture, with the camera's way from one pose to the next.
private struct HeartLayers: View, Animatable {
    var pose: HologramPose
    var focus: HeartFocus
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

    nonisolated var animatableData: AnimatablePair<HologramPose, AnimatablePair<Double, Double>> {
        get { AnimatablePair(pose, AnimatablePair(focus.heart, focus.lungs)) }
        set {
            pose = newValue.first
            focus.heart = newValue.second.first
            focus.lungs = newValue.second.second
        }
    }

    var body: some View {
        let cache = cache, pose = pose, focus = focus, vitals = vitals, measured = measured, selected = selected
        let widths = widths, moves = moves
        // Thirty frames a second are enough for a heartbeat.
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !runs)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas(rendersAsynchronously: true) { context, size in
                let key = HeartPicture.Key(size: size, pose: pose, oxygen: vitals.oxygen)
                HeartRenderer.draw(context, cache.picture(key) { HeartRenderer.picture(key) }, vitals: vitals, focus: focus,
                                   measured: measured, selected: selected, widths: widths, time: moves ? time : nil)
            }
        }
    }
}

/// The heart and the lungs from one pose, at rest: what the beat and the breath then only move and stretch.
struct HeartPicture {
    struct Key: Equatable {
        var size: CGSize
        var pose: HologramPose
        var oxygen: Double?
    }

    /// A surface with shadow and light, and the fine dots on it.
    struct Layer {
        var surface: SolidBuffer.Picture?
        var dots: [HologramFill]
    }

    let camera: HologramCamera
    /// Breathed out, with the windpipe behind them.
    let windpipe: Layer
    let lungs: Layer
    /// From the back to the front: the aorta and the veins, the heart, and the pulmonary artery.
    let vessels: Layer
    let heart: Layer
    let pulmonary: Layer
}

enum HeartRenderer {
    static let distance: Float = 1.65
    private static let light = simd_normalize(SIMD3<Float>(-0.42, 0.62, 0.66))
    private static let half = simd_normalize(light + [0, 0, 1])

    /// A surface's colour from shadow to light.
    private struct Ramp {
        let stops: [SIMD3<Float>]

        func color(_ tone: Float) -> SIMD3<Float> {
            let place = min(max(tone, 0), 0.999) * Float(stops.count - 1)
            let index = Int(place)
            return simd_mix(stops[index], stops[index + 1], SIMD3(repeating: place - Float(index)))
        }
    }
    private static let muscle = Ramp(stops: [[0.34, 0.05, 0.10], [0.58, 0.12, 0.17], [0.77, 0.23, 0.26], [0.89, 0.41, 0.39], [0.99, 0.78, 0.73]])
    private static let artery = Ramp(stops: [[0.50, 0.08, 0.10], [0.78, 0.20, 0.17], [0.91, 0.38, 0.31], [0.97, 0.63, 0.55], [1, 0.90, 0.86]])
    private static let vein = Ramp(stops: [[0.15, 0.18, 0.40], [0.27, 0.34, 0.62], [0.44, 0.52, 0.78], [0.66, 0.72, 0.90], [0.92, 0.94, 1]])
    private static let tissue = Ramp(stops: [[0.66, 0.28, 0.44], [0.86, 0.54, 0.64], [0.96, 0.76, 0.80], [1, 0.93, 0.94]])
    /// Lung above the oxygen level.
    private static let pale = Ramp(stops: [[0.60, 0.57, 0.62], [0.78, 0.75, 0.79], [0.90, 0.88, 0.91], [0.98, 0.97, 0.98]])
    private static let cartilage = Ramp(stops: [[0.58, 0.40, 0.48], [0.80, 0.64, 0.70], [0.93, 0.83, 0.86], [1, 0.96, 0.97]])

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

    static func camera(_ size: CGSize, _ pose: HologramPose) -> HologramCamera {
        HologramCamera(size: size, height: HeartModel.height, distance: distance, pose: pose, pitch: 0.06, fill: 1)
    }

    // MARK: Once for each pose

    static func picture(_ key: HeartPicture.Key) -> HeartPicture {
        let camera = camera(key.size, key.pose)
        let scale = camera.scale(at: 0), model = HeartModel.shared

        typealias Dot = (point: HeartModel.Point, screen: CGPoint, z: Float, normal: SIMD3<Float>)
        /// The points that face the viewer, and those just round the edge, which close the outline.
        func facing(_ kinds: HeartModel.Kind...) -> [(kind: HeartModel.Kind, dots: [Dot])] {
            kinds.map { kind in
                (kind, model[kind].compactMap { point in
                    let normal = camera.rotate(point.normal)
                    guard normal.z > -0.35 else { return nil }
                    let (screen, r) = camera.project(point.position)
                    return camera.visibility(screen) > 0 ? (point, screen, r.z, normal) : nil
                })
            }
        }
        func layer(_ parts: [(kind: HeartModel.Kind, dots: [Dot])], spacing: Float, grain: (SIMD3<Float>, Float, Float),
                   behind other: SolidBuffer? = nil, color: (HeartModel.Kind, Dot) -> SIMD4<Float>) -> (HeartPicture.Layer, SolidBuffer) {
            let reach = spacing * scale
            var buffer = SolidBuffer(around: parts.flatMap { $0.dots.map(\.screen) }, margin: reach * 1.9, in: key.size,
                                     cell: reach * 0.36, thickness: spacing * 3.5)
            for (_, dots) in parts {
                for dot in dots where dot.normal.z > 0 { buffer.cover(dot.screen, radius: reach * 1.05, z: dot.z) }
            }
            var fine = DotBatch(colors: 1, radii: [grain.1 * scale])
            for (kind, dots) in parts {
                for dot in dots where other?.hides(dot.screen, dot.z, by: 0.003) != true {
                    var value = color(kind, dot)
                    value.w *= camera.visibility(dot.screen)
                    buffer.paint(dot.screen, radius: reach * 1.9, z: dot.z, value)
                    if dot.normal.z > 0.12, !buffer.hides(dot.screen, dot.z, by: spacing * 1.3) {
                        fine.add(dot.screen, color: 0, alpha: value.w * grain.2, size: 0)
                    }
                }
            }
            return (HeartPicture.Layer(surface: buffer.picture(), dots: fine.fills([grain.0])), buffer)
        }
        /// Lit from above on the left, with a highlight, and darker in the grooves.
        func tone(_ dot: Dot, shine: Float) -> Float {
            let lambert = max(simd_dot(dot.normal, light), 0)
            let highlight = pow(max(simd_dot(dot.normal, half), 0), 36)
            let edge = pow(1 - max(dot.normal.z, 0), 3)
            return (0.12 + 0.58 * lambert) * (0.35 + 0.65 * dot.point.shade) + shine * highlight + 0.12 * edge
        }
        /// The vessels fade out where they leave the chest, inside the picture.
        func fade(_ p: SIMD3<Float>) -> Float {
            min(max((1.408 - p.y) / 0.045, 0), 1) * min(max((0.072 - abs(p.x)) / 0.025, 0), 1) * min(max((p.y - 1.102) / 0.055, 0), 1)
        }

        let spacing = HeartModel.heartSpacing
        let grain = (SIMD3<Float>(0.25, 0.02, 0.06), spacing * 0.2, Float(0.2))
        let (vessels, behind) = layer(facing(.artery, .vein), spacing: spacing, grain: grain) { kind, dot in
            SIMD4((kind == .artery ? artery : vein).color(tone(dot, shine: 0.28)), fade(dot.point.position))
        }
        let (heart, _) = layer(facing(.heart), spacing: spacing, grain: grain, behind: behind) { _, dot in
            SIMD4(muscle.color(tone(dot, shine: 0.22)), 1)
        }
        let (pulmonary, _) = layer(facing(.pulmonary), spacing: spacing, grain: grain) { _, dot in
            // It grows out of the muscle.
            let root = min(max((dot.point.shade - 0.45) / 0.45, 0), 1)
            return SIMD4(vein.color(tone(dot, shine: 0.28)), fade(dot.point.position) * root * root * (3 - 2 * root))
        }
        let (windpipe, _) = layer(facing(.windpipe), spacing: spacing, grain: (CirculationOrgan.lungs.rgb, spacing * 0.2, 0.2)) { _, dot in
            SIMD4(cartilage.color(tone(dot, shine: 0.2) + 0.12), min(max((1.436 - dot.point.position.y) / 0.045, 0), 1))
        }

        // The lungs fill from the base to the oxygen saturation; from 95 %, the normal range, they are full.
        let low = HeartModel.lungHeights.lowerBound, high = HeartModel.lungHeights.upperBound
        let level = low + (high - low) * Float(min(max(key.oxygen ?? 1, 0), 1) / 0.95)
        var (lungs, _) = layer(facing(.lung), spacing: HeartModel.lungSpacing,
                               grain: (CirculationOrgan.lungs.rgb, 0.0009, 0.42)) { _, dot in
            let ramp = dot.point.position.y > level ? pale : tissue
            return SIMD4(ramp.color(tone(dot, shine: 0.12) * 1.1), 0.72)
        }
        // The airways show through the tissue.
        var airways = DotBatch(colors: 1, radii: [0.0006 * scale, 0.0010 * scale])
        for point in model[.airway] {
            let (screen, _) = camera.project(point.position)
            airways.add(screen, color: 0, alpha: (0.10 + 0.34 * point.shade) * camera.visibility(screen), size: point.shade > 0.6 ? 1 : 0)
        }
        lungs.dots += airways.fills([CirculationOrgan.lungs.rgb])
        return HeartPicture(camera: camera, windpipe: windpipe, lungs: lungs, vessels: vessels, heart: heart, pulmonary: pulmonary)
    }

    // MARK: Frame by frame

    /// The heart and the lungs at `time`; nil for a still picture.
    static func draw(_ context: GraphicsContext, _ picture: HeartPicture, vitals: CirculationVitals, focus: HeartFocus,
                     measured: Set<CirculationMeasure>, selected: CirculationMeasure?, widths: [CirculationMeasure: CGFloat],
                     time: Double?) {
        let camera = picture.camera, size = camera.size
        let unit = camera.scale(at: 0) / 900
        // Beats and breaths a second, from the measurements, or a calm 66 and twelve a minute without them.
        let beatRate = min(max(vitals.restingPulse ?? 66, 36), 110) / 60
        let breathRate = min(max(vitals.breathing ?? 12, 6), 30) / 60
        let squeeze = time.map { squeeze($0, rate: beatRate) } ?? 0
        let beatPhase = Float(((time ?? 0) * beatRate).truncatingRemainder(dividingBy: 1))
        let breath = time.map { breath($0, rate: breathRate) } ?? 0.5
        /// Today's pulse minutes light the heart.
        let lit = Float(min(max(vitals.pulseShare ?? 0, 0), 1))

        // The heart squeezes towards its base, where the great vessels hold it; the lungs swell out from the middle of
        // the chest and down with the diaphragm, their tops still.
        let beat = CGAffineTransform.scaling(1 - 0.05 * squeeze, 1 - 0.06 * squeeze, about: camera.project(HeartModel.heartBase).0)
        let breathe = CGAffineTransform.scaling(1 + 0.035 * breath, 1 + 0.05 * breath, about: camera.project(HeartModel.lungRoot).0)

        func draw(_ layer: HeartPicture.Layer, _ transform: CGAffineTransform = .identity, in context: GraphicsContext) {
            var context = context
            context.concatenate(transform)
            if let surface = layer.surface { context.draw(surface.image, in: surface.frame) }
            context.fill(layer.dots)
        }

        var stepped = context
        stepped.opacity = focus.lungs
        draw(picture.windpipe, breathe, in: stepped)
        draw(picture.lungs, breathe, in: stepped)

        // The glow of the heart, brighter with the pulse minutes, and a wave out of it with each beat once it has some.
        let heart = camera.project(HeartModel.heartCenter).0
        let heartColor = HologramPalette.color(CirculationOrgan.heart.rgb)
        HologramLabel.glow(at: heart, radius: CGFloat(unit * (98 + 14 * squeeze)), color: heartColor,
                           strength: Double(0.16 + 0.5 * lit * (0.6 + 0.4 * squeeze)) * focus.heart, context: context)
        if lit > 0, time != nil, beatPhase < 0.7 {
            let radius = CGFloat(unit * (66 + 56 * beatPhase))
            let ring = Path(ellipseIn: CGRect(x: heart.x - radius, y: heart.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(ring, with: .color(heartColor.opacity(Double(0.4 * lit * (1 - beatPhase / 0.7)) * focus.heart)), lineWidth: 1.2)
        }
        // As one when it steps back, so the vessels behind it do not show through.
        func drawHeart(in context: GraphicsContext) {
            draw(picture.vessels, in: context)
            draw(picture.heart, beat, in: context)
            draw(picture.pulmonary, in: context)
        }
        if focus.heart < 1 {
            stepped.opacity = focus.heart
            stepped.drawLayer { layer in
                layer.opacity = 1
                drawHeart(in: layer)
            }
        } else {
            drawHeart(in: context)
        }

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
                               opacity: chosen ? 0.9 : measuredNow ? 0.6 : 0.45, chosen: chosen, halo: true, context: context)
        }
    }
}

/**
 A surface given as dots, drawn as a picture with soft shadows: each dot spreads its colour over the squares around it,
 and only the nearest surface in each square counts. It also tells what the surface hides.
 */
struct SolidBuffer {
    struct Picture {
        let image: Image
        let frame: CGRect
    }

    /// The squares, and where the first one lies.
    private struct Grid {
        let origin: SIMD2<Float>
        let cell: Float
        let columns: Int
        let rows: Int

        /// Those within `radius` of a point, each with its distance as a share of the radius, squared.
        func spread(_ point: CGPoint, _ radius: Float, _ body: (Int, Float) -> Void) {
            let x = (Float(point.x) - origin.x) / cell, y = (Float(point.y) - origin.y) / cell, reach = radius / cell
            guard x + reach > 0, y + reach > 0 else { return }
            let left = max(Int(x - reach), 0), right = min(Int(x + reach), columns - 1)
            let top = max(Int(y - reach), 0), bottom = min(Int(y + reach), rows - 1)
            guard left <= right, top <= bottom else { return }
            for row in top...bottom {
                let dy = Float(row) + 0.5 - y
                for column in left...right {
                    let dx = Float(column) + 0.5 - x
                    let share = (dx * dx + dy * dy) / (reach * reach)
                    if share < 1 { body(row * columns + column, share) }
                }
            }
        }
    }

    private let grid: Grid
    /// How far behind the nearest dot the same surface can be, where it turns away.
    private let thickness: Float
    private var depths: [Float]
    /// Red, green, blue and opacity, each times the weight.
    private var sums: [SIMD4<Float>]
    private var weights: [Float]

    /// Room for the points with a margin, inside the picture.
    init(around points: [CGPoint], margin: Float, in size: CGSize, cell: Float, thickness: Float) {
        self.thickness = thickness
        var low = SIMD2<Float>(Float(size.width), Float(size.height)), high = SIMD2<Float>.zero
        for point in points {
            let p = SIMD2<Float>(Float(point.x), Float(point.y))
            low = simd_min(low, p - margin)
            high = simd_max(high, p + margin)
        }
        low = simd_max(low, .zero)
        high = simd_max(simd_min(high, SIMD2(Float(size.width), Float(size.height))), low)
        grid = Grid(origin: low, cell: cell, columns: Int((high.x - low.x) / cell) + 1, rows: Int((high.y - low.y) / cell) + 1)
        let count = grid.columns * grid.rows
        depths = Array(repeating: -.infinity, count: count)
        sums = Array(repeating: .zero, count: count)
        weights = Array(repeating: 0, count: count)
    }

    /// First for every dot that faces the viewer: how near the surface is.
    mutating func cover(_ point: CGPoint, radius: Float, z: Float) {
        let grid = grid
        depths.withUnsafeMutableBufferPointer { depths in
            grid.spread(point, radius) { index, _ in if depths[index] < z { depths[index] = z } }
        }
    }

    /// Then its colour, with the opacity last, where nothing is nearer.
    mutating func paint(_ point: CGPoint, radius: Float, z: Float, _ color: SIMD4<Float>) {
        let grid = grid, depths = depths, thickness = thickness
        sums.withUnsafeMutableBufferPointer { sums in
            weights.withUnsafeMutableBufferPointer { weights in
                grid.spread(point, radius) { index, share in
                    guard z > depths[index] - thickness else { return }
                    let weight = (1 - share) * (1 - share)
                    sums[index] += color * weight
                    weights[index] += weight
                }
            }
        }
    }

    /// Whether the surface is more than `margin` in front of the point.
    func hides(_ point: CGPoint, _ z: Float, by margin: Float) -> Bool {
        let column = Int(((Float(point.x) - grid.origin.x) / grid.cell).rounded(.down))
        let row = Int(((Float(point.y) - grid.origin.y) / grid.cell).rounded(.down))
        guard column >= 0, row >= 0, column < grid.columns, row < grid.rows else { return false }
        return depths[row * grid.columns + column] > z + margin
    }

    func picture() -> Picture? {
        let (columns, rows) = (grid.columns, grid.rows)
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        pixels.withUnsafeMutableBufferPointer { pixels in
            for index in weights.indices where weights[index] > 0.6 {
                let value = sums[index] / weights[index]
                // The outline runs where the dots' weight is about half of what it is inside, so it is smooth.
                let cover = min((weights[index] - 0.6) / 0.6, 1) * value.w
                let color = SIMD4<Float>(value.x * cover, value.y * cover, value.z * cover, cover)
                let bytes = simd_clamp(color * 255, .zero, SIMD4(repeating: 255))
                for k in 0..<4 { pixels[index * 4 + k] = UInt8(bytes[k]) }
            }
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return Picture(image: Image(decorative: image, scale: 1).interpolation(.high),
                       frame: CGRect(x: CGFloat(grid.origin.x), y: CGFloat(grid.origin.y),
                                     width: CGFloat(Float(columns) * grid.cell), height: CGFloat(Float(rows) * grid.cell)))
    }
}

private extension CGAffineTransform {
    static func scaling(_ x: Float, _ y: Float, about center: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: CGFloat(x), y: CGFloat(y))
            .translatedBy(x: -center.x, y: -center.y)
    }
}
