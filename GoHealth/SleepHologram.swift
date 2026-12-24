import SwiftUI
import simd

/// Sleep's colours: the stages', as in the night's chart.
enum SleepPalette {
    static func rgb(_ stage: SleepStage) -> SIMD3<Float> {
        switch stage {
        case .deep: [0.16, 0.24, 0.62]
        case .light: [0.33, 0.56, 0.93]
        case .rem: [0.56, 0.32, 0.82]
        case .awake: [0.92, 0.47, 0.36]
        case .unspecified: [0.32, 0.42, 0.72]
        }
    }

    static func color(_ stage: SleepStage) -> Color { HologramPalette.color(rgb(stage)) }

    /// The goals' colours: time asleep in the blue of Sömn on Återhämtning, the others as their stages.
    static func color(_ goal: SleepGoal) -> Color {
        switch goal {
        case .asleep: BalancePalette.sleep
        case .rem: color(SleepStage.rem)
        case .awake: color(SleepStage.awake)
        }
    }

    /// The lighter shade a goal's column fades to at the bottom.
    static func light(_ goal: SleepGoal) -> Color {
        switch goal {
        case .asleep: BalancePalette.sleepLight
        case .rem: Color(red: 0.77, green: 0.60, blue: 0.96)
        case .awake: Color(red: 0.98, green: 0.72, blue: 0.60)
        }
    }

    /// A score's colour, with the steps of its rating: green from where the calendar turns green.
    static func score(_ total: Int) -> Color {
        switch total {
        case SleepMean.green...: KostPalette.good
        case 45...: KostPalette.low
        default: KostPalette.poor
        }
    }

    static func symbol(_ goal: SleepGoal) -> String {
        switch goal {
        case .asleep: "moon.fill"
        case .rem: "sparkles"
        case .awake: "eye"
        }
    }
}

/// What the brain does in the hologram.
enum SleepScene: Equatable {
    /// All four parts in their own colours, with slow waves.
    case overview
    /// The night at a moment, 0 to 1.
    case moment(Double)
    /// Played from a time on, a whole night in `SleepPlay.duration` seconds.
    case playing(since: Date)

    /// Where in the night it is at a date; nil outside the night.
    func moment(at date: Date) -> Double? {
        switch self {
        case .overview: nil
        case .moment(let moment): moment
        case .playing(let start): min(max(date.timeIntervalSince(start) / SleepPlay.duration, 0), 1)
        }
    }
}

/**
 Sömn's hologram: the head from Återhämtning asleep on a pillow, in fine dots, with the brain at work inside. Each of the
 four labels is a stage with its time that night, and points at the part of the brain behind it. While the night is
 played, or a finger follows its chart, the part at work lights up and the waves over the cortex change with the stage. A
 chosen label turns the head to its part, as the other holograms do.
 */
struct SleepHologram: View {
    let night: SleepNight
    /// What each label says, and nil where the night has no stages.
    let values: [SleepPart: String]
    let scene: SleepScene
    @Binding var selected: SleepPart?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false
    /// How wide each label is, so its line starts at its edge.
    @State private var widths: [SleepPart: CGFloat] = [:]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let pose = selected?.pose ?? SleepModel.resting
            SleepLayers(pose: pose, timeline: night.timeline, measured: Set(values.keys), scene: scene, selected: selected,
                        widths: widths, moves: !reduceMotion, runs: onScreen && !reduceMotion)
                .animation(reduceMotion ? nil : HologramPose.turn, value: pose)
            ForEach(SleepPart.allCases) { part in
                let slot = SleepRenderer.slot(part, in: size)
                let left = slot.minX < size.width / 2
                label(part, alignment: left ? .leading : .trailing)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[part] = $0 }
                    .frame(width: slot.width, height: slot.height, alignment: left ? .leading : .trailing)
                    .position(x: slot.midX, y: slot.midY)
            }
        }
        .onScreen($onScreen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Den sovande hjärnan med nattens sömnstadier")
    }

    private func label(_ part: SleepPart, alignment: HorizontalAlignment) -> some View {
        let chosen = selected == part
        return HologramTag(title: part.stage.title, status: values[part] ?? "—", color: SleepPalette.color(part.stage),
                           active: values[part] != nil, chosen: chosen, alignment: alignment) {
            withAnimation(.easeInOut(duration: 0.25)) { selected = chosen ? nil : part }
        }
        .accessibilityLabel("\(part.stage.title), \(part.organ): \(values[part] ?? "ingen mätning")")
    }
}

/// The hologram's two layers, with the camera's way from one pose to the next.
private struct SleepLayers: View, Animatable {
    var pose: HologramPose
    let timeline: [SleepSegment]
    let measured: Set<SleepPart>
    let scene: SleepScene
    let selected: SleepPart?
    let widths: [SleepPart: CGFloat]
    /// Whether the waves run at all: not with Reduce Motion.
    let moves: Bool
    /// Whether they do so now: not while the hologram is out of sight.
    let runs: Bool
    @State private var cache = HologramCache<SleepPicture.Key, SleepPicture>()

    nonisolated var animatableData: HologramPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        let cache = cache, pose = pose, timeline = timeline, measured = measured, scene = scene, selected = selected
        let widths = widths, moves = moves
        func picture(_ size: CGSize) -> SleepPicture {
            let key = SleepPicture.Key(size: size, pose: pose)
            return cache.picture(key) { SleepRenderer.picture(key) }
        }
        return ZStack {
            Canvas(rendersAsynchronously: true) { context, size in
                context.fill(picture(size).still)
            }
            .opacity(selected == nil ? 1 : 0.6)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !runs)) { tick in
                let time = tick.date.timeIntervalSinceReferenceDate
                let moment = scene.moment(at: tick.date)
                Canvas(rendersAsynchronously: true) { context, size in
                    // A chosen part is the one at work; else the moment's; else all of them.
                    let weights = selected.map { chosen in SleepPart.allCases.map { $0 == chosen ? Float(1) : 0 } }
                        ?? moment.map { SleepPlay.weights(timeline, at: $0) }
                    SleepRenderer.draw(context, picture(size), weights: weights, measured: measured, selected: selected,
                                       widths: widths, time: moves ? time : nil)
                }
            }
        }
    }
}

/// The sleeping head from one pose: everything that is the same from frame to frame.
struct SleepPicture {
    struct Key: Equatable {
        var size: CGSize
        var pose: HologramPose
    }

    let key: Key
    let camera: HologramCamera
    /// The size of the dots: 1 at the hologram's usual size.
    let unit: Float
    /// The skin, the pillow and the brain's grey parts.
    let still: [HologramFill]
    /// The cortex by band from the forehead and back, each in three strengths, faint to clear.
    let cortex: [[Path]]
    /// The deep parts' dots.
    let cores: [SleepPart: Path]
    /// The paths from the deep parts to the cortex, that signals run along.
    let paths: [(part: SleepPart, points: [CGPoint])]
}

enum SleepRenderer {
    static let distance: Float = 7.5
    /// The cortex's strengths, as shares of full.
    private static let strengths: [Float] = [0.16, 0.40, 0.80]
    private static let light = simd_normalize(SIMD3<Float>(-0.40, 0.80, 0.45))
    /// Grey skin, magenta edge, tissue, the pillow, its seam and the lashes.
    private static let palette: [SIMD3<Float>] = [
        HologramPalette.grey, HologramPalette.accent, BrainRenderer.tissue, [0.50, 0.56, 0.78], [0.36, 0.42, 0.72], [0.22, 0.20, 0.30],
    ]

    /// Deep and light sleep on the left, REM and awake on the right, clear of the score in the corner.
    static func slot(_ part: SleepPart, in size: CGSize) -> CGRect {
        switch part {
        case .cortex: HologramLabel.slot(left: true, at: 0.10, in: size)
        case .thalamus: HologramLabel.slot(left: true, at: 0.90, in: size)
        case .hypothalamus: HologramLabel.slot(left: false, at: 0.40, in: size)
        case .brainstem: HologramLabel.slot(left: false, at: 0.90, in: size)
        }
    }

    // MARK: Once for each pose

    static func picture(_ key: SleepPicture.Key) -> SleepPicture {
        // Seen from a little above the bed.
        let camera = HologramCamera(size: key.size, height: SleepModel.height, distance: distance, pose: key.pose, pitch: 0.13, fill: 0.98)
        let unit = Float(key.size.height) / 270
        var still = DotBatch(colors: palette.count, unit: unit, zoom: key.pose.zoom)
        var cortex = Array(repeating: Array(repeating: Path(), count: strengths.count), count: SleepModel.bands)
        var cores: [SleepPart: Path] = [:]
        func dot(_ path: inout Path, _ point: CGPoint, _ radius: Float) {
            let radius = CGFloat(radius * unit * (1 + (key.pose.zoom - 1) * 0.5))
            path.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
        }

        for point in SleepModel.shared.points {
            let (screen, r) = camera.project(point.position)
            let visible = camera.visibility(screen)
            guard visible > 0 else { continue }
            let normal = camera.rotate(point.normal)
            let lambert = max(simd_dot(normal, light), 0)
            switch point.kind {
            case .skin:
                // The neck and the shoulders fade out towards the feet.
                let fade = min(max((1.52 - point.position.x) / 0.55, 0), 1)
                let rim = pow(1 - abs(normal.z), 3)
                let alpha = 0.10 + 0.42 * pow(lambert, 1.3) * (normal.z > 0 ? 1 : 0.22) + rim * 0.62
                still.add(screen, color: rim > 0.36 ? 1 : 0, alpha: alpha * fade * visible, size: rim > 0.36 ? 1 : 0)
            case .profile:
                let fade = min(max((1.25 - point.position.x) / 0.35, 0), 1)
                still.add(screen, color: 1, alpha: 0.80 * fade * visible, size: 1)
            case .lash:
                guard normal.z > -0.5 else { continue }
                still.add(screen, color: 5, alpha: 0.85 * point.shade * visible, size: 1)
            case .tissue:
                still.add(screen, color: 2, alpha: (0.08 + 0.30 * point.shade) * visible, size: 1)
            case .pillow:
                // Brightest where it faces the light, and fainter under the head.
                let rim = pow(1 - abs(normal.z), 2)
                still.add(screen, color: 3, alpha: (0.10 + 0.34 * (1 - lambert) + 0.10 * rim) * (point.shade < 0.4 ? 0.5 : 1) * visible, size: 1)
            case .seam:
                still.add(screen, color: 4, alpha: (normal.z > 0 ? 0.55 : 0.22) * visible, size: 1)
            case .cortex:
                let depth = min(max((r.z + 0.9) / 1.8, 0), 1)
                let alpha = (0.10 + 0.95 * pow(point.shade, 1.5)) * (0.5 + 0.5 * max(simd_dot(normal, light), 0)) * (0.25 + 0.75 * depth) * visible
                let level = alpha > 0.55 ? 2 : alpha > 0.26 ? 1 : 0
                guard alpha > 0.05 else { continue }
                dot(&cortex[point.band][level], screen, 0.95)
            case .core:
                guard let part = point.part else { continue }
                dot(&cores[part, default: Path()], screen, 1.25)
            }
        }
        let paths = SleepModel.shared.paths.map { path in (path.part, path.points.map { camera.project($0).0 }) }
        return SleepPicture(key: key, camera: camera, unit: unit, still: still.fills(palette), cortex: cortex, cores: cores, paths: paths)
    }

    // MARK: Frame by frame

    /// What moves, at `time`; nil for a still picture. `weights` is how much each part is at work, nil for all of them
    /// in their own colours.
    static func draw(_ context: GraphicsContext, _ picture: SleepPicture, weights: [Float]?, measured: Set<SleepPart>,
                     selected: SleepPart?, widths: [SleepPart: CGFloat], time: Double?) {
        let camera = picture.camera, size = picture.key.size, zoom = picture.key.pose.zoom, unit = picture.unit
        let clock = time ?? 0.6
        func work(_ part: SleepPart) -> Float { weights?[part.rawValue] ?? 0 }

        // The cortex takes the colour and the waves of the part at work; at rest it is deep sleep's own.
        var tint = SIMD3<Float>.zero, total: Float = 0
        for part in SleepPart.allCases where work(part) > 0 {
            tint += SleepPalette.rgb(part.stage) * work(part)
            total += work(part)
        }
        let resting = measured.isEmpty ? BrainRenderer.tissue : SleepPalette.rgb(.deep)
        tint = total > 0 ? tint / total : resting
        let color = HologramPalette.color(tint)

        // A soft light through the whole brain, and one behind the part at work.
        let middle = camera.project(SleepModel.lay(SleepModel.centers[.cortex]!)).0
        let swell = time == nil ? 0.5 : Float(0.5 + 0.5 * sin(clock * 1.3))
        HologramLabel.glow(at: middle, radius: min(CGFloat(unit * zoom * 100), size.height * 0.5), color: color, strength: Double(0.14 + 0.07 * swell), context: context)
        for part in SleepPart.allCases where part != .cortex {
            let strength = weights == nil ? (measured.contains(part) ? 0.45 : 0) : work(part)
            guard strength > 0.02 else { continue }
            HologramLabel.glow(at: camera.project(SleepModel.lay(SleepModel.centers[part]!)).0, radius: CGFloat(unit * zoom * (30 + 8 * swell)),
                               color: SleepPalette.color(part.stage), strength: Double(0.55 * strength), context: context)
        }

        for band in 0..<SleepModel.bands {
            var shine: Float = 0
            if total > 0 {
                for part in SleepPart.allCases where work(part) > 0 { shine += SleepPlay.wave(part, band: band, time: clock) * work(part) / total }
            } else {
                shine = 0.30 + 0.45 * SleepPlay.wave(.cortex, band: band, time: clock * 0.6)
            }
            for (level, path) in picture.cortex[band].enumerated() where !path.isEmpty {
                let alpha = strengths[level] * (0.38 + 0.95 * shine)
                context.fill(path, with: .color(color.opacity(Double(min(alpha, 1)))))
            }
        }

        // Signals from the deep part at work out to the cortex.
        for part in SleepPart.allCases where part != .cortex {
            let strength = weights == nil ? 0 : work(part)
            guard strength > 0.1 else { continue }
            let speed = part == .thalamus ? 0.38 : part == .brainstem ? 0.85 : 0.6
            var trail = Path(), signal = Path()
            for (index, path) in picture.paths.filter({ $0.part == part }).enumerated() {
                let front = (clock * speed + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
                for (step, point) in path.points.enumerated() {
                    let lit = abs(Double(step) / Double(path.points.count - 1) - front) < 0.07
                    let radius = CGFloat((lit ? 1.5 : 0.6) * unit * (1 + (zoom - 1) * 0.5))
                    let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
                    if lit { signal.addEllipse(in: rect) } else { trail.addEllipse(in: rect) }
                }
            }
            let own = SleepPalette.color(part.stage)
            context.fill(trail, with: .color(own.opacity(Double(0.35 * strength))))
            context.fill(signal, with: .color(own.opacity(Double(strength))))
        }

        for part in SleepPart.allCases {
            guard let path = picture.cores[part] else { continue }
            let has = measured.contains(part)
            let strength: Float = weights == nil ? (has ? 0.78 : 0.3) : 0.22 + 0.78 * work(part)
            context.fill(path, with: .color((has ? SleepPalette.color(part.stage) : .gray).opacity(Double(strength))))
        }

        // From each label to its part, on the side that faces the viewer; a chosen label's alone.
        for part in SleepPart.allCases where selected == nil || selected == part {
            guard let target = SleepModel.anchors[part]?.map({ camera.project(SleepModel.lay($0)) }).max(by: { $0.1.z < $1.1.z })?.0 else { continue }
            let has = measured.contains(part), chosen = selected == part
            var slot = slot(part, in: size)
            if let width = widths[part] {
                slot = CGRect(x: slot.minX < size.width / 2 ? slot.minX : slot.maxX - width, y: slot.minY, width: width, height: slot.height)
            }
            let opacity = chosen ? 0.9 : !has ? 0.22 : weights == nil ? 0.5 : 0.2 + 0.7 * Double(work(part))
            HologramLabel.line(from: slot, in: size, to: target, behind: false, color: has ? SleepPalette.color(part.stage) : .gray,
                               opacity: opacity, chosen: chosen, context: context)
        }
    }
}
