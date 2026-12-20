import SwiftUI
import simd

/**
 Grounding's brain as a hologram: the grey bust from Hem, see-through, with the brain inside. The four parts that
 grounding works on light up in turn as today's chapter is heard; the amygdala starts as a red alarm and calms. It
 stands still until a label is chosen: then it turns to that part, in the middle and closer, and back when the label is
 tapped again.
 */
struct BrainHologram: View {
    /// Today's share of the goal, 0 to 1.
    let progress: Double
    @Binding var selected: BrainRegion?
    var crop = BrainCrop.bust

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false
    /// How wide each label is, so its line starts at its edge.
    @State private var widths: [BrainRegion: CGFloat] = [:]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let pose = selected?.pose ?? crop.resting
            BrainLayers(pose: pose, crop: crop, lit: BrainRegion.allCases.map { $0.activation(progress) >= 1 }, selected: selected,
                        widths: widths, moves: !reduceMotion, runs: onScreen && !reduceMotion)
                .animation(reduceMotion ? nil : HologramPose.turn, value: pose)
            ForEach(BrainRegion.allCases) { region in
                let slot = BrainRenderer.slot(region, in: size, crop)
                let left = slot.minX < size.width / 2
                label(region, alignment: left ? .leading : .trailing)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[region] = $0 }
                    .frame(width: slot.width, height: slot.height, alignment: left ? .leading : .trailing)
                    .position(x: slot.midX, y: slot.midY)
            }
        }
        .onScreen($onScreen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Hjärnan med fyra områden som grounding tränar")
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

/// The hologram's two layers, with the camera's way from one pose to the next.
private struct BrainLayers: View, Animatable {
    var pose: HologramPose
    let crop: BrainCrop
    /// Which regions are lit, in their own order.
    let lit: [Bool]
    let selected: BrainRegion?
    let widths: [BrainRegion: CGFloat]
    /// Whether the amygdala pulses and signals run down the vagus nerves: not with Reduce Motion.
    let moves: Bool
    /// Whether they do so now: not while the hologram is out of sight.
    let runs: Bool
    @State private var cache = HologramCache<BrainPicture.Key, BrainPicture>()

    nonisolated var animatableData: HologramPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        let cache = cache, pose = pose, crop = crop, lit = lit, selected = selected, widths = widths, moves = moves
        func picture(_ size: CGSize) -> BrainPicture {
            let key = BrainPicture.Key(size: size, pose: pose, crop: crop, lit: lit, selected: selected)
            return cache.picture(key) { BrainRenderer.picture(key) }
        }
        return ZStack {
            Canvas(rendersAsynchronously: true) { context, size in
                BrainRenderer.drawStill(context, picture(size))
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !runs)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                Canvas(rendersAsynchronously: true) { context, size in
                    BrainRenderer.draw(context, picture(size), widths: widths, time: moves ? time : nil)
                }
            }
        }
    }
}

/// The brain from one pose: everything that is the same from frame to frame.
struct BrainPicture {
    struct Key: Equatable {
        var size: CGSize
        var pose: HologramPose
        var crop: BrainCrop
        /// Which regions are lit, in their own order.
        var lit: [Bool]
        var selected: BrainRegion?

        func isLit(_ region: BrainRegion) -> Bool { lit[region.rawValue] }
    }

    let key: Key
    let camera: HologramCamera
    /// The bust and the brain, without the amygdala.
    let still: [HologramFill]
    /// The projector's rings under the bust.
    let rings: Path
    /// The amygdala's dots, which pulse.
    let amygdala: Path
    /// The vagus nerves' dots, from the brainstem (0) down to the chest (1), which signals run along.
    let nerve: [(point: CGPoint, along: Float, visible: Float)]
}

enum BrainRenderer {
    static let tissue = SIMD3<Float>(0.40, 0.36, 0.50)
    static let alarm = SIMD3<Float>(0.88, 0.18, 0.20)
    static let distance: Float = 7.5

    static func color(_ rgb: SIMD3<Float>) -> Color { HologramPalette.color(rgb) }

    static func status(_ region: BrainRegion, _ activation: Double) -> String {
        switch (region, activation >= 1) {
        case (.amygdala, false): "Larm på"
        case (.amygdala, true): "Lugn"
        case (_, false): "Låst"
        case (_, true): "Aktiv"
        }
    }

    /// Where each label sits: the prefrontal cortex and the amygdala on the left, the insula and the vagus nerve on
    /// the right.
    static func slot(_ region: BrainRegion, in size: CGSize, _ crop: BrainCrop) -> CGRect {
        let head = crop == .head
        return switch region {
        case .prefrontal: HologramLabel.slot(left: true, at: head ? 0.20 : 0.13, in: size)
        case .amygdala: HologramLabel.slot(left: true, at: head ? 0.52 : 0.42, in: size)
        case .insula: HologramLabel.slot(left: false, at: head ? 0.38 : 0.30, in: size)
        case .vagus: HologramLabel.slot(left: false, at: head ? 0.80 : 0.62, in: size)
        }
    }

    /// The region's colour now: the amygdala from alarm red to calm, the others from grey to their own.
    private static func tint(_ region: BrainRegion, _ key: BrainPicture.Key) -> SIMD3<Float> {
        region == .amygdala ? (key.isLit(region) ? HologramPalette.accent : alarm) : key.isLit(region) ? region.rgb : tissue
    }

    // MARK: Once for each pose

    static func picture(_ key: BrainPicture.Key) -> BrainPicture {
        // A little from above, so the top of the head shows.
        let camera = HologramCamera(size: key.size, height: key.crop.height, distance: distance,
                                    pose: key.pose, pitch: 0.14)
        let unit = unit(key)
        // Where the neck or the shoulders have faded out: further down as the camera comes closer, for the vagus nerve.
        let floor = max(key.crop.bottom - (key.pose.zoom - 1) * 2, BrainModel.bottom)
        func fade(_ y: Float) -> Float { min(max((y - floor) / 0.37, 0), 1) }
        let light = simd_normalize(SIMD3<Float>(-0.45, 0.65, 0.62))
        // Colours by index: grey skin, magenta edge, tissue, then the four regions.
        let palette = [HologramPalette.grey, HologramPalette.accent, tissue] + BrainRegion.allCases.map { tint($0, key) }
        var still = DotBatch(colors: palette.count, unit: unit, zoom: key.pose.zoom)
        var amygdala = Path()
        var nerve: [(point: CGPoint, along: Float, visible: Float)] = []
        let dim: Float = key.selected == nil ? 1 : 0.4

        for point in BrainModel.shared.points {
            let (screen, r) = camera.project(point.position)
            let visible = camera.visibility(screen)
            guard visible > 0 else { continue }
            guard point.part != .head else {
                let normal = camera.rotate(point.normal)
                let rim = pow(1 - abs(normal.z), 3)
                let lambert = max(simd_dot(normal, light), 0)
                var alpha = 0.07 + 0.4 * pow(lambert, 1.3) * (normal.z > 0 ? 1 : 0.22) + rim * 0.4
                alpha *= fade(point.position.y)
                still.add(screen, color: rim > 0.42 ? 1 : 0, alpha: alpha * visible, size: 0)
                continue
            }
            if point.region == .amygdala {
                let radius = CGFloat(1.5 * unit * (1 + (key.pose.zoom - 1) * 0.5))
                amygdala.addEllipse(in: CGRect(x: screen.x - radius, y: screen.y - radius, width: radius * 2, height: radius * 2))
                continue
            }
            let depth = min(max((r.z + 1.0) / 2.0, 0), 1)
            let lambert = point.normal == .zero ? 0.8 : 0.55 + 0.45 * max(simd_dot(camera.rotate(point.normal), light), 0)
            let ridge = point.part == .cortex ? pow(point.shade, 1.6) : point.shade
            var alpha = (0.05 + 0.6 * ridge) * lambert * (0.35 + 0.65 * depth)
            if let region = point.region {
                let a: Float = key.isLit(region) ? 1 : 0
                if point.part == .nerve {
                    alpha = 0.18 + 0.3 * a
                    nerve.append((screen, point.shade, visible))
                } else {
                    alpha = alpha * (0.9 + 1.1 * a) + a * 0.12
                }
                if key.selected != nil && key.selected != region { alpha *= dim }
                if key.selected == region { alpha = min(alpha * 1.5 + 0.1, 1) }
            } else {
                alpha *= dim
            }
            if key.crop == .head { alpha *= fade(point.position.y) }
            still.add(screen, color: point.region.map { 3 + $0.rawValue } ?? 2, alpha: min(alpha, 1) * visible,
                      size: point.part == .core ? 3 : point.part == .nerve ? 2 : 1)
        }

        var rings = Path()
        let radius = CGFloat(0.8 * unit)
        for ring: Float in key.crop == .bust ? [1.12, 1.32] : [] {
            for step in 0..<72 where step % 3 != 0 || ring > 1.2 {
                let angle = Float(step) / 72 * 2 * .pi
                let (point, _) = camera.project([cos(angle) * ring, BrainModel.bottom + 0.06, sin(angle) * ring * 0.55])
                guard camera.visibility(point) > 0.5 else { continue }
                rings.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            }
        }
        return BrainPicture(key: key, camera: camera, still: still.fills(palette), rings: rings, amygdala: amygdala, nerve: nerve)
    }

    /// The size of the dots: 1 for a whole bust 380 points high.
    private static func unit(_ key: BrainPicture.Key) -> Float {
        Float(key.size.height) / 380 * BrainCrop.bust.height / key.crop.height
    }

    /// The glow behind a lit region's parts.
    private static func glow(_ region: BrainRegion, _ strength: Float, _ context: GraphicsContext, _ picture: BrainPicture) {
        guard strength > 0.02, let anchors = BrainModel.shared.anchors[region] else { return }
        let unit = unit(picture.key) * picture.key.pose.zoom
        let focus: Float = picture.key.selected == nil || picture.key.selected == region ? 1 : 0.35
        for anchor in anchors {
            let (point, r) = picture.camera.project(anchor)
            let radius = CGFloat(unit * (region == .vagus ? 30 : 24) * (0.75 + 0.25 * strength)) * (r.z > -0.2 ? 1 : 0.8)
            HologramLabel.glow(at: point, radius: radius, color: color(region == .amygdala ? tint(region, picture.key) : region.rgb),
                               strength: Double(0.34 * strength * focus), context: context)
        }
    }

    static func drawStill(_ context: GraphicsContext, _ picture: BrainPicture) {
        context.fill(picture.rings, with: .color(color(HologramPalette.accent).opacity(0.28)))
        for region in BrainRegion.allCases where region != .amygdala && picture.key.isLit(region) {
            glow(region, 1, context, picture)
        }
        context.fill(picture.still)
    }

    // MARK: Frame by frame

    /// What moves, at `time`; nil for a still picture.
    static func draw(_ context: GraphicsContext, _ picture: BrainPicture, widths: [BrainRegion: CGFloat], time: Double?) {
        let key = picture.key
        // The amygdala: a fast alarm, or a calm pulse once it is lit.
        let calm = key.isLit(.amygdala)
        let pulse = time.map { Float(0.5 + 0.5 * sin($0 * (calm ? 1.7 : 7.5))) } ?? 0.6
        glow(.amygdala, calm ? 0.5 + 0.3 * pulse : 0.8 * pulse, context, picture)
        var alpha = calm ? 0.35 + 0.25 * pulse : 0.35 + 0.4 * pulse
        if let selected = key.selected { alpha = selected == .amygdala ? min(alpha * 1.5 + 0.1, 1) : alpha * 0.4 }
        context.fill(picture.amygdala, with: .color(color(tint(.amygdala, key)).opacity(Double(alpha + 0.035))))

        // Signals travel down the vagus nerves once they are awake.
        if key.isLit(.vagus) {
            let wave = time.map { Float(($0 * 0.45).truncatingRemainder(dividingBy: 1)) } ?? 0.5
            let radius = CGFloat(1.5 * unit(key) * (1 + (key.pose.zoom - 1) * 0.5))
            var signal = Path()
            for dot in picture.nerve where abs(dot.along - wave) < 0.06 && dot.visible > 0.5 {
                signal.addEllipse(in: CGRect(x: dot.point.x - radius, y: dot.point.y - radius, width: radius * 2, height: radius * 2))
            }
            let focus = key.selected == nil || key.selected == .vagus ? 1 : 0.4
            context.fill(signal, with: .color(color(BrainRegion.vagus.rgb).opacity(0.95 * focus)))
        }

        // From each label to its part, on the side that faces the viewer; a chosen label's alone.
        for region in BrainRegion.allCases where key.selected == nil || key.selected == region {
            guard let anchors = BrainModel.shared.anchors[region],
                  let (target, r) = anchors.map({ picture.camera.project($0) }).max(by: { $0.1.z < $1.1.z }) else { continue }
            let active = key.isLit(region) || region == .amygdala
            let chosen = key.selected == region
            var slot = slot(region, in: key.size, key.crop)
            if let width = widths[region] {
                slot = CGRect(x: slot.minX < key.size.width / 2 ? slot.minX : slot.maxX - width, y: slot.minY, width: width, height: slot.height)
            }
            HologramLabel.line(from: slot, in: key.size, to: target, behind: r.z < -0.15,
                               color: active ? color(region == .amygdala ? tint(region, key) : region.rgb) : .gray,
                               opacity: chosen ? 0.9 : active ? 0.5 : 0.22, chosen: chosen, context: context)
        }
    }
}
