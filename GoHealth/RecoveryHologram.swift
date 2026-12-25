import SwiftUI
import simd

/**
 Återhämtning's brain as a hologram, in the same dots as the heart on Fysisk aktivitet: the head from Grounding, see-through,
 with six values around it. Sleep on the left points at the parts that make it, the body on the right at the hippocampus,
 the brainstem and the vagus nerve. A part is green when its value is good or normal for the person, orange when it is off
 and grey when it is not measured. The brainstem beats at the resting pulse, signals run down the vagus nerve, and once
 today's HPₘ are reached BDNF rises from the hippocampi. It stands still until a label is chosen: then it turns to that part, and back when the
 label is tapped again.
 */
struct RecoveryHologram: View {
    let values: [RecoveryMeasure: RecoveryValue]
    @Binding var selected: RecoveryMeasure?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false
    /// How wide each label is, so its line starts at its edge.
    @State private var widths: [RecoveryMeasure: CGFloat] = [:]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let pose = selected?.pose ?? BrainCrop.head.resting
            let shown = RecoveryMeasure.shown(values)
            RecoveryLayers(pose: pose, values: values, shown: shown, selected: selected, widths: widths,
                           moves: !reduceMotion, runs: onScreen && !reduceMotion)
                .animation(reduceMotion ? nil : HologramPose.turn, value: pose)
            ForEach(shown) { measure in
                let slot = RecoveryRenderer.slot(measure, in: size)
                label(measure)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[measure] = $0 }
                    .frame(width: slot.width, height: slot.height, alignment: measure.isSleep ? .leading : .trailing)
                    .position(x: slot.midX, y: slot.midY)
            }
        }
        .onScreen($onScreen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Hjärnan med dina värden för sömn och återhämtning")
    }

    private func label(_ measure: RecoveryMeasure) -> some View {
        let value = values[measure], chosen = selected == measure
        return HologramTag(title: measure.title, status: value.map(measure.status) ?? "—",
                           color: RecoveryRenderer.color(value?.state), active: value != nil, chosen: chosen,
                           alignment: measure.isSleep ? .leading : .trailing) {
            withAnimation(.easeInOut(duration: 0.25)) { selected = chosen ? nil : measure }
        }
        .accessibilityLabel("\(measure.spoken): \(Self.spoken(measure, value))")
    }

    private static func spoken(_ measure: RecoveryMeasure, _ value: RecoveryValue?) -> String {
        guard let value else { return "ingen mätning" }
        if measure == .bdnf { return value.state == .good ? "stiger, dagens HPₘ är nått" : measure.format(value.value) }
        let judged = switch value.state {
        case .good: measure.isSleep || measure == .calm ? ", bra" : ", normalt för dig"
        case .low: measure == .hrv ? ", under ditt normala" : ", under målet"
        case .high: ", över ditt normala"
        case .unknown: ""
        }
        return "\(measure.format(value.value))\(judged)"
    }
}

/// The hologram's two layers, with the camera's way from one pose to the next.
private struct RecoveryLayers: View, Animatable {
    var pose: HologramPose
    let values: [RecoveryMeasure: RecoveryValue]
    let shown: [RecoveryMeasure]
    let selected: RecoveryMeasure?
    let widths: [RecoveryMeasure: CGFloat]
    /// Whether the brainstem beats and the signals run: not with Reduce Motion.
    let moves: Bool
    /// Whether it does so now: not while the hologram is out of sight.
    let runs: Bool
    @State private var cache = HologramCache<RecoveryPicture.Key, RecoveryPicture>()

    nonisolated var animatableData: HologramPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        let cache = cache, pose = pose, values = values, shown = shown, selected = selected, widths = widths, moves = moves
        var states: [RecoveryMeasure: RecoveryValue.State] = [:]
        for measure in shown { states[measure.place] = values[measure]?.state }
        let places = states
        func picture(_ size: CGSize) -> RecoveryPicture {
            let key = RecoveryPicture.Key(size: size, pose: pose, states: places, selected: selected?.place)
            return cache.picture(key) { RecoveryRenderer.picture(key) }
        }
        return ZStack {
            Canvas(rendersAsynchronously: true) { context, size in
                context.fill(picture(size).still)
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !runs)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                Canvas(rendersAsynchronously: true) { context, size in
                    RecoveryRenderer.draw(context, picture(size), values: values, shown: shown, widths: widths, time: moves ? time : nil)
                }
            }
        }
    }
}

/// The head from one pose: everything that is the same from frame to frame.
struct RecoveryPicture {
    struct Key: Equatable {
        var size: CGSize
        var pose: HologramPose
        /// How each place's value is; nothing for one that is not measured.
        var states: [RecoveryMeasure: RecoveryValue.State]
        /// The chosen place.
        var selected: RecoveryMeasure?
    }

    let key: Key
    let camera: HologramCamera
    let still: [HologramFill]
    /// The vagus nerves' dots, from the brainstem (0) down to the chest (1), which signals run along.
    let nerve: [(point: CGPoint, along: Float, visible: Float)]
}

enum RecoveryRenderer {
    static let good = SIMD3<Float>(0.10, 0.52, 0.34)
    static let off = SIMD3<Float>(0.80, 0.38, 0.06)

    static func rgb(_ state: RecoveryValue.State?) -> SIMD3<Float> {
        switch state {
        case .good: good
        case .low, .high: off
        case .unknown, nil: BrainRenderer.tissue
        }
    }

    static func color(_ state: RecoveryValue.State?) -> Color { HologramPalette.color(rgb(state)) }

    /// Sleep on the left, the body on the right.
    static func slot(_ measure: RecoveryMeasure, in size: CGSize) -> CGRect {
        HologramLabel.slot(left: measure.isSleep, at: CGFloat(measure.height), in: size)
    }

    /// The size of the dots: 1 for a whole bust 380 points high.
    private static func unit(_ size: CGSize) -> Float {
        Float(size.height) / 380 * BrainCrop.bust.height / BrainCrop.head.height
    }

    // MARK: Once for each pose

    private static let places: [RecoveryMeasure] = [.deep, .sleep, .rem, .bdnf, .restingPulse, .hrv]

    static func picture(_ key: RecoveryPicture.Key) -> RecoveryPicture {
        // A little from above, so the top of the head shows.
        let camera = HologramCamera(size: key.size, height: BrainCrop.head.height, distance: BrainRenderer.distance,
                                    pose: key.pose, pitch: 0.14)
        // Where the neck has faded out: further down as the camera comes closer.
        let floor = max(BrainCrop.head.bottom - (key.pose.zoom - 1) * 2, BrainModel.bottom)
        func fade(_ y: Float) -> Float { min(max((y - floor) / 0.37, 0), 1) }
        let light = simd_normalize(SIMD3<Float>(-0.45, 0.65, 0.62))
        // Colours by index: grey skin, magenta edge, tissue, then the six places. The cortex is most of the picture, so
        // it is only tinted.
        let palette = [HologramPalette.grey, HologramPalette.accent, BrainRenderer.tissue] + places.map { place in
            let color = rgb(key.states[place])
            return place == .deep ? simd_mix(BrainRenderer.tissue, color, SIMD3<Float>(repeating: 0.7)) : color
        }
        var dots = DotBatch(colors: palette.count, unit: unit(key.size), zoom: key.pose.zoom)
        var nerve: [(point: CGPoint, along: Float, visible: Float)] = []

        for point in RecoveryModel.shared.points {
            let (screen, r) = camera.project(point.position)
            let visible = camera.visibility(screen) * fade(point.position.y)
            guard visible > 0 else { continue }
            if point.part == .head {
                let normal = camera.rotate(point.normal)
                let rim = pow(1 - abs(normal.z), 3)
                let lambert = max(simd_dot(normal, light), 0)
                let alpha = 0.07 + 0.4 * pow(lambert, 1.3) * (normal.z > 0 ? 1 : 0.22) + rim * 0.4
                dots.add(screen, color: rim > 0.42 ? 1 : 0, alpha: alpha * visible, size: 0)
                continue
            }
            let depth = min(max((r.z + 1) / 2, 0), 1)
            let lambert = point.normal == .zero ? 0.8 : 0.55 + 0.45 * max(simd_dot(camera.rotate(point.normal), light), 0)
            let measured = point.place.map { key.states[$0] != nil } ?? false
            var alpha: Float
            switch point.part {
            // The deep parts show through the cortex.
            case .core: alpha = measured ? 0.45 + 0.35 * point.shade : 0.22
            case .nerve: alpha = measured ? 0.5 : 0.18
            case .cortex: alpha = (0.05 + 0.55 * pow(point.shade, 1.6)) * lambert * (0.35 + 0.65 * depth)
            default: alpha = (0.05 + 0.5 * point.shade) * lambert * (0.35 + 0.65 * depth)
            }
            if let selected = key.selected { alpha = point.place == selected ? min(alpha * 1.4 + 0.08, 1) : alpha * 0.4 }
            if point.part == .nerve { nerve.append((screen, point.shade, visible)) }
            dots.add(screen, color: point.place.flatMap { places.firstIndex(of: $0) }.map { 3 + $0 } ?? 2,
                     alpha: min(alpha, 1) * visible, size: point.part == .core || point.part == .nerve ? 2 : 1)
        }
        return RecoveryPicture(key: key, camera: camera, still: dots.fills(palette), nerve: nerve)
    }

    // MARK: Frame by frame

    /// What moves, at `time`; nil for a still picture.
    static func draw(_ context: GraphicsContext, _ picture: RecoveryPicture, values: [RecoveryMeasure: RecoveryValue],
                     shown: [RecoveryMeasure], widths: [RecoveryMeasure: CGFloat], time: Double?) {
        let key = picture.key, unit = unit(key.size) * key.pose.zoom
        func focus(_ place: RecoveryMeasure) -> Double { key.selected == nil || key.selected == place ? 1 : 0.35 }

        // Each measured part glows; the pulse's centre with each beat.
        for place in places where place != .deep && place != .hrv {
            guard let state = key.states[place] else { continue }
            let swell: Float = switch place {
            case .restingPulse: time.map { HeartRenderer.squeeze($0, rate: min(max(values[.restingPulse]?.value ?? 60, 36), 110) / 60) } ?? 0.5
            default: 0.5
            }
            for anchor in place.anchors {
                HologramLabel.glow(at: picture.camera.project(anchor).0, radius: CGFloat(unit * (17 + 7 * swell)), color: color(state),
                                   strength: Double(0.18 + 0.24 * swell) * focus(place), context: context)
            }
        }

        // BDNF rises from both hippocampi once today's HPₘ are reached.
        if key.states[.bdnf] == .good {
            let step = CGFloat(unit * 7), width = CGFloat(unit * 5)
            for anchor in RecoveryMeasure.bdnf.anchors {
                let base = picture.camera.project(anchor).0
                for index in 0..<3 {
                    let along = CGFloat(((time ?? 0.4) * 0.35 + Double(index) / 3).truncatingRemainder(dividingBy: 1))
                    let tip = CGPoint(x: base.x, y: base.y - step - along * step * 5)
                    var arrow = Path()
                    arrow.move(to: CGPoint(x: tip.x - width, y: tip.y + width))
                    arrow.addLine(to: tip)
                    arrow.addLine(to: CGPoint(x: tip.x + width, y: tip.y + width))
                    context.stroke(arrow, with: .color(color(.good).opacity(0.9 * sin(Double(along) * .pi) * focus(.bdnf))),
                                   style: StrokeStyle(lineWidth: max(1.4, CGFloat(unit) * 1.6), lineCap: .round, lineJoin: .round))
                }
            }
        }

        // Signals travel down the vagus nerves.
        if let state = key.states[.hrv] {
            let wave = time.map { Float(($0 * 0.45).truncatingRemainder(dividingBy: 1)) } ?? 0.5
            let radius = CGFloat(1.5 * self.unit(key.size) * (1 + (key.pose.zoom - 1) * 0.5))
            var signal = Path()
            for dot in picture.nerve where abs(dot.along - wave) < 0.06 && dot.visible > 0.5 {
                signal.addEllipse(in: CGRect(x: dot.point.x - radius, y: dot.point.y - radius, width: radius * 2, height: radius * 2))
            }
            context.fill(signal, with: .color(color(state).opacity(0.95 * focus(.hrv))))
        }

        // From each label to its part, the nearest of a pair; a chosen label's alone.
        for measure in shown where key.selected == nil || key.selected == measure.place {
            let points = measure.anchors.map { picture.camera.project($0).0 }
            guard let target = measure.isSleep ? points.min(by: { $0.x < $1.x }) : points.max(by: { $0.x < $1.x }) else { continue }
            let state = key.states[measure.place], chosen = key.selected != nil
            var slot = slot(measure, in: key.size)
            if let width = widths[measure] {
                slot = CGRect(x: measure.isSleep ? slot.minX : slot.maxX - width, y: slot.minY, width: width, height: slot.height)
            }
            HologramLabel.line(from: slot, in: key.size, to: target, behind: false, color: state == nil ? .gray : color(state),
                               opacity: chosen ? 0.9 : state == nil ? 0.22 : 0.5, chosen: chosen, context: context)
        }
    }
}
