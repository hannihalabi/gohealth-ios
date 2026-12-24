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
    /// Played over and over from a time on.
    case playing(since: Date, pace: SleepPace)

    /// Where in the night it is at a date, and how much that moment stands out from the whole night, 0 to 1.
    func frame(at date: Date) -> (moment: Double, focus: Double) {
        switch self {
        case .overview: (1, 0)
        case .moment(let moment): (moment, 1)
        case .playing(let start, let pace): pace.frame(date.timeIntervalSince(start))
        }
    }

    var isPlaying: Bool { if case .playing = self { true } else { false } }
}

/**
 Sömn's hologram: the head from Återhämtning asleep on a pillow, in fine dots, with the brain at work inside. Each of the
 four labels is a stage with its time that night, and points at the part of the brain behind it. While the night is
 played, or a finger follows its chart, the part at work beats and sends rings through the head, the waves over the cortex
 and the light around it change with the stage, and in REM the eye darts under its lid and dreams leave the head. A chosen label turns
 the head to its part, as the other holograms do.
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
            // The label of the stage the night is in steps forward.
            TimelineView(.animation(minimumInterval: 0.2, paused: !(scene.isPlaying && onScreen && selected == nil))) { tick in
                let working = working(at: tick.date)
                ZStack {
                    ForEach(SleepPart.allCases) { part in
                        let slot = SleepRenderer.slot(part, in: size)
                        let left = slot.minX < size.width / 2
                        label(part, working: working, alignment: left ? .leading : .trailing)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[part] = $0 }
                            .scaleEffect(working == part ? 1.10 : 1, anchor: left ? .leading : .trailing)
                            .opacity(working == nil || working == part ? 1 : 0.5)
                            .frame(width: slot.width, height: slot.height, alignment: left ? .leading : .trailing)
                            .position(x: slot.midX, y: slot.midY)
                    }
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: working)
            }
        }
        .onScreen($onScreen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Den sovande hjärnan med nattens sömnstadier")
    }

    /// The part at work at a date; nil while the whole night shows or a label is chosen.
    private func working(at date: Date) -> SleepPart? {
        let frame = scene.frame(at: date)
        guard selected == nil, frame.focus > 0.5 else { return nil }
        return SleepPlay.stage(night.timeline, at: frame.moment).flatMap(SleepPart.init)
    }

    private func label(_ part: SleepPart, working: SleepPart?, alignment: HorizontalAlignment) -> some View {
        let chosen = selected == part
        return HologramTag(title: part.stage.title, status: values[part] ?? "—", color: SleepPalette.color(part.stage),
                           active: values[part] != nil, chosen: chosen, done: working == part, alignment: alignment) {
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
                let frame = scene.frame(at: tick.date)
                Canvas(rendersAsynchronously: true) { context, size in
                    // A chosen part is the one at work; else the moment's; else all of them.
                    let weights = selected.map { chosen in SleepPart.allCases.map { $0 == chosen ? Float(1) : 0 } }
                        ?? SleepPlay.weights(timeline, at: frame.moment)
                    SleepRenderer.draw(context, picture(size), weights: weights, focus: selected == nil ? Float(frame.focus) : 1,
                                       measured: measured, selected: selected, widths: widths, time: moves ? time : nil)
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
    /// The cortex's clearest dots by band, larger, for the crest of a wave.
    let crests: [Path]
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
        var crests = Array(repeating: Path(), count: SleepModel.bands)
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
                if level > 0 { dot(&crests[point.band], screen, 1.65) }
            case .core:
                guard let part = point.part else { continue }
                dot(&cores[part, default: Path()], screen, 1.25)
            }
        }
        let paths = SleepModel.shared.paths.map { path in (path.part, path.points.map { camera.project($0).0 }) }
        return SleepPicture(key: key, camera: camera, unit: unit, still: still.fills(palette), cortex: cortex, crests: crests, cores: cores, paths: paths)
    }

    // MARK: Frame by frame

    /// What moves, at `time`; nil for a still picture. `weights` is how much each part is at work, and `focus` how much
    /// that shows: at 0 all of them rest in their own colours.
    static func draw(_ context: GraphicsContext, _ picture: SleepPicture, weights: [Float], focus: Float, measured: Set<SleepPart>,
                     selected: SleepPart?, widths: [SleepPart: CGFloat], time: Double?) {
        let camera = picture.camera, size = picture.key.size, zoom = picture.key.pose.zoom, unit = picture.unit
        let clock = time ?? 0.6
        func work(_ part: SleepPart) -> Float { weights[part.rawValue] }
        func mix(_ rest: Float, _ working: Float) -> Float { rest + (working - rest) * focus }
        func place(_ point: SIMD3<Float>) -> CGPoint { camera.project(point).0 }

        // The cortex takes the colour and the waves of the part at work; at rest it is deep sleep's own.
        var tint = SIMD3<Float>.zero, total: Float = 0
        for part in SleepPart.allCases where work(part) > 0 {
            tint += SleepPalette.rgb(part.stage) * work(part)
            total += work(part)
        }
        let resting = measured.isEmpty ? BrainRenderer.tissue : SleepPalette.rgb(.deep)
        tint = resting + ((total > 0 ? tint / total : resting) - resting) * focus
        let color = HologramPalette.color(tint)

        // Light around the whole head, in the stage's colour and breathing as the sleeper does, and one in the brain.
        let middle = place(SleepModel.lay(SleepModel.centers[.cortex]!))
        let swell = time == nil ? 0.5 : Float(0.5 + 0.5 * sin(clock * 1.3))
        let halo = min(CGFloat(unit * zoom * (112 + 12 * swell)), size.height * 0.50)
        let light = Double(mix(0.16 + 0.05 * swell, 0.32 + 0.16 * swell))
        // It thins out early, so nothing is left of it at the edge of the picture.
        let fades: [(strength: Double, at: CGFloat)] = [(1, 0), (0.62, 0.38), (0.16, 0.72), (0, 1)]
        let stops = fades.map { Gradient.Stop(color: color.opacity(light * $0.strength), location: $0.at) }
        context.fill(Path(ellipseIn: CGRect(x: middle.x - halo, y: middle.y - halo, width: halo * 2, height: halo * 2)),
                     with: .radialGradient(Gradient(stops: stops), center: middle, startRadius: 0, endRadius: halo))
        for part in SleepPart.allCases where part != .cortex {
            let strength = mix(measured.contains(part) ? 0.45 : 0, work(part) * 1.5)
            guard strength > 0.02 else { continue }
            HologramLabel.glow(at: place(SleepModel.lay(SleepModel.centers[part]!)), radius: CGFloat(unit * zoom * (32 + 12 * swell)),
                               color: SleepPalette.color(part.stage), strength: Double(0.55 * strength), context: context)
        }

        for band in 0..<SleepModel.bands {
            let rest: Float = 0.30 + 0.45 * SleepPlay.wave(.cortex, band: band, time: clock * 0.6)
            var shine: Float = 0
            for part in SleepPart.allCases where work(part) > 0 { shine += SleepPlay.wave(part, band: band, time: clock) * work(part) / total }
            if total == 0 { shine = rest }
            for (level, path) in picture.cortex[band].enumerated() where !path.isEmpty {
                let alpha = strengths[level] * mix(0.38 + 0.95 * rest, 0.30 + 1.25 * shine)
                context.fill(path, with: .color(color.opacity(Double(min(alpha, 1)))))
            }
            // The crest of the wave swells.
            let crest = mix(0, shine * shine * 0.85)
            if crest > 0.03 { context.fill(picture.crests[band], with: .color(color.opacity(Double(min(crest, 1))))) }
        }

        if focus > 0.02 {
            for part in SleepPart.allCases where work(part) > 0.05 {
                ripples(context, from: place(SleepModel.lay(SleepModel.centers[part]!)), part: part, strength: work(part) * focus,
                        reach: CGFloat(unit * zoom), time: time)
            }
            signals(context, picture, work: { work($0) * focus }, clock: clock)
            if work(.brainstem) > 0.05, let time {
                dreams(context, picture, strength: work(.brainstem) * focus, time: time)
            }
            eye(context, at: place(SleepModel.eye), rem: work(.brainstem) * focus, awake: work(.hypothalamus) * focus,
                reach: CGFloat(unit * zoom), clock: clock)
        }

        for part in SleepPart.allCases {
            guard let path = picture.cores[part] else { continue }
            let has = measured.contains(part), busy = work(part) * focus
            let strength = mix(has ? 0.78 : 0.3, 0.22 + 0.78 * work(part))
            // The part at work beats.
            let center = place(SleepModel.lay(SleepModel.centers[part]!)), scale = 1 + CGFloat(busy * (0.10 + 0.22 * beat(part, clock)))
            var own = context
            own.translateBy(x: center.x, y: center.y)
            own.scaleBy(x: scale, y: scale)
            own.translateBy(x: -center.x, y: -center.y)
            own.fill(path, with: .color((has ? SleepPalette.color(part.stage) : .gray).opacity(Double(min(strength, 1)))))
        }

        // From each label to its part, on the side that faces the viewer; a chosen label's alone.
        for part in SleepPart.allCases where selected == nil || selected == part {
            guard let target = SleepModel.anchors[part]?.map({ camera.project(SleepModel.lay($0)) }).max(by: { $0.1.z < $1.1.z })?.0 else { continue }
            let has = measured.contains(part), chosen = selected == part
            var slot = slot(part, in: size)
            if let width = widths[part] {
                // A label that has stepped forward is a little wider.
                let wide = width * (selected == nil ? 1 + 0.10 * CGFloat(work(part) * focus) : 1)
                slot = CGRect(x: slot.minX < size.width / 2 ? slot.minX : slot.maxX - wide, y: slot.minY, width: wide, height: slot.height)
            }
            let opacity = chosen ? 0.9 : !has ? 0.22 : Double(mix(0.5, 0.12 + 0.85 * work(part)))
            HologramLabel.line(from: slot, in: size, to: target, behind: false, color: has ? SleepPalette.color(part.stage) : .gray,
                               opacity: opacity, chosen: chosen, context: context)
        }
    }

    /// How a part beats while it is at work, 0 to 1: calmly in deep sleep, in bursts in light sleep, quickly in REM.
    private static func beat(_ part: SleepPart, _ clock: Double) -> Float {
        switch part {
        case .cortex: Float(0.5 + 0.5 * sin(clock * 2.6))
        case .thalamus: SleepPlay.wave(.thalamus, band: 0, time: clock)
        case .brainstem: Float(0.5 + 0.3 * sin(clock * 8.3) + 0.2 * sin(clock * 13.1))
        case .hypothalamus: Float(0.5 + 0.5 * sin(clock * 5.2))
        }
    }

    /// Dotted rings that spread from the part at work: wide and slow in deep sleep, small and close in REM.
    private static func ripples(_ context: GraphicsContext, from center: CGPoint, part: SleepPart, strength: Float, reach: CGFloat, time: Double?) {
        let (count, period, radius): (Int, Double, CGFloat) = switch part {
        case .cortex: (2, 4.6, 128)
        case .thalamus: (2, 2.6, 88)
        case .brainstem: (3, 2.1, 78)
        case .hypothalamus: (2, 3.0, 84)
        }
        let color = SleepPalette.color(part.stage)
        for index in 0..<count {
            let phase = ((time ?? 1.1) / period + Double(index) / Double(count)).truncatingRemainder(dividingBy: 1)
            let wide = reach * (14 + (radius - 14) * CGFloat(1 - pow(1 - phase, 1.7)))
            let fade = Double(strength) * sin(.pi * min(phase * 1.25 + 0.12, 1)) * 0.75
            guard fade > 0.02 else { continue }
            let ring = Path(ellipseIn: CGRect(x: center.x - wide, y: center.y - wide, width: wide * 2, height: wide * 2))
            context.stroke(ring, with: .color(color.opacity(fade)), style: StrokeStyle(lineWidth: 1.9 * reach, lineCap: .round, dash: [0.01, 5.2 * reach]))
        }
    }

    /// Signals from the deep part at work out to the cortex, each with a tail.
    private static func signals(_ context: GraphicsContext, _ picture: SleepPicture, work: (SleepPart) -> Float, clock: Double) {
        let grown = CGFloat(picture.unit * (1 + (picture.key.pose.zoom - 1) * 0.5))
        for part in SleepPart.allCases where part != .cortex {
            let strength = work(part)
            guard strength > 0.1 else { continue }
            let speed = part == .thalamus ? 0.38 : part == .brainstem ? 0.85 : 0.6
            var trail = Path(), tail = Path(), head = Path()
            for (index, path) in picture.paths.filter({ $0.part == part }).enumerated() {
                let front = (clock * speed + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
                for (step, point) in path.points.enumerated() {
                    let behind = front - Double(step) / Double(path.points.count - 1)
                    let radius = grown * (abs(behind) < 0.06 ? 2.3 : behind > 0 && behind < 0.22 ? 1.4 : 0.6)
                    let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
                    if abs(behind) < 0.06 { head.addEllipse(in: rect) } else if behind > 0 && behind < 0.22 { tail.addEllipse(in: rect) } else { trail.addEllipse(in: rect) }
                }
            }
            let own = SleepPalette.color(part.stage)
            context.fill(trail, with: .color(own.opacity(Double(0.35 * strength))))
            context.fill(tail, with: .color(own.opacity(Double(0.65 * strength))))
            context.fill(head, with: .color(own.opacity(Double(strength))))
        }
    }

    /// Dreams: in REM, dots leave the brain through the crown and the forehead and are gone.
    private static func dreams(_ context: GraphicsContext, _ picture: SleepPicture, strength: Float, time: Double) {
        let reach = CGFloat(picture.unit * picture.key.pose.zoom), steps = 3
        var paths = Array(repeating: Path(), count: steps)
        for index in 0..<40 {
            let seed = Double(index) * 0.618_034, own = seed.truncatingRemainder(dividingBy: 1)
            let phase = (time * (0.20 + 0.08 * own) + seed * 3.7).truncatingRemainder(dividingBy: 1)
            // From the crown to the brow, swaying a little on the way out.
            let around = 3.0 - Double(index) / 39 * 1.95 + 0.10 * sin(time * 1.4 + seed * 9)
            let far = Float(0.55 + 0.62 * phase)
            let point = picture.camera.project(SleepModel.lay([0, 0.30 - far * Float(cos(around)), 0.05 + far * Float(sin(around))])).0
            let radius = reach * CGFloat(1.2 + 1.5 * own) * CGFloat(1 - 0.35 * phase)
            let light = sin(.pi * phase)
            paths[min(Int(light * Double(steps)), steps - 1)].addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
        }
        let color = SleepPalette.color(SleepStage.rem), levels: [Double] = [0.14, 0.42, 0.75]
        for (step, path) in paths.enumerated() {
            context.fill(path, with: .color(color.opacity(Double(strength) * levels[step])))
        }
    }

    /// The eye under its lid: in REM it darts back and forth, and awake it glows.
    private static func eye(_ context: GraphicsContext, at point: CGPoint, rem: Float, awake: Float, reach: CGFloat, clock: Double) {
        if awake > 0.05 {
            HologramLabel.glow(at: point, radius: reach * 26, color: SleepPalette.color(SleepStage.awake), strength: Double(0.75 * awake), context: context)
        }
        guard rem > 0.05 else { return }
        // Quick jumps with short rests between.
        let color = SleepPalette.color(SleepStage.rem)
        let jump = tanh(3.5 * sin(clock * 7.4)) * 0.6 + tanh(3 * sin(clock * 4.3 + 1)) * 0.4
        HologramLabel.glow(at: point, radius: reach * 22, color: color, strength: Double(0.60 * rem), context: context)
        let at = CGPoint(x: point.x + reach * CGFloat(6 * jump), y: point.y + reach * 1.5), radius = reach * 3.4
        context.fill(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)), with: .color(color.opacity(Double(rem))))
    }
}
