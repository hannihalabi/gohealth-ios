import SwiftUI
import simd

/**
 Fysisk aktivitet's circulation as a hologram, first on Aktivitet: a see-through chest in the grey of the avatar on Hem
 with the heart, the lungs and the great vessels. The heart beats at the resting pulse and glows as the day's pulse
 minutes add up; the lungs breathe at the breathing rate and fill to the oxygen saturation; blood runs out through the
 arteries in surges and back through the veins. Labels on the right point at the heart, from the ceiling (today's
 highest pulse) through the pulse minutes and HRV to the floor (the resting pulse); those on the left at the lungs: the
 breathing rate, VO₂ max and the oxygen saturation. It stands still until a label is chosen: then it turns to that part,
 in the middle and closer, and back when the label is tapped again. A scroll that starts on it always scrolls.
 */
struct HeartHologram: View {
    /// What each label says.
    let values: [CirculationMeasure: CirculationValue]
    let vitals: CirculationVitals
    @Binding var selected: CirculationMeasure?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let pose = selected?.pose ?? HeartModel.resting
            HeartLayers(pose: pose, vitals: vitals, measured: Set(values.filter(\.value.measured).keys),
                        selected: selected, moves: !reduceMotion, runs: onScreen && !reduceMotion)
                .animation(reduceMotion ? nil : HologramPose.turn, value: pose)
            ForEach(CirculationMeasure.allCases) { measure in
                let slot = HeartRenderer.slot(measure, in: size)
                let left = slot.minX < size.width / 2
                label(measure, alignment: left ? .leading : .trailing)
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

/// The hologram's two layers, with the camera's way from one pose to the next.
private struct HeartLayers: View, Animatable {
    var pose: HologramPose
    let vitals: CirculationVitals
    /// The labels with a value, whose lines are coloured.
    let measured: Set<CirculationMeasure>
    let selected: CirculationMeasure?
    /// Whether the heart beats, the lungs breathe and the blood runs: not with Reduce Motion.
    let moves: Bool
    /// Whether they do so now: not while the hologram is out of sight.
    let runs: Bool
    @State private var cache = HologramCache<HeartPicture.Key, HeartPicture>()

    nonisolated var animatableData: HologramPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        let cache = cache, pose = pose, vitals = vitals, measured = measured, selected = selected, moves = moves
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
                    HeartRenderer.draw(context, picture(size), measured: measured, time: moves ? time : nil)
                }
            }
        }
    }
}

/// The circulation from one pose: everything that is the same from frame to frame.
struct HeartPicture {
    struct Key: Equatable {
        var size: CGSize
        var pose: HologramPose
        var vitals: CirculationVitals
        var selected: CirculationMeasure?
    }

    /// A vessel's centre line on screen, from where the blood comes to where it goes.
    struct Stream {
        let vessel: HeartModel.Vessel
        let length: Float
        /// How far apart its ends are in the rhythm, so the vessels do not pulse alike.
        let offset: Float
        let line: [(point: CGPoint, fade: Float)]

        func at(_ t: Float) -> (point: CGPoint, fade: Float) {
            let place = t * Float(line.count - 1)
            let index = min(Int(place), line.count - 2)
            let (a, b, k) = (line[index], line[index + 1], place - Float(index))
            return (CGPoint(x: a.point.x + (b.point.x - a.point.x) * CGFloat(k),
                            y: a.point.y + (b.point.y - a.point.y) * CGFloat(k)), a.fade + (b.fade - a.fade) * k)
        }
    }

    let key: Key
    let camera: HologramCamera
    /// The skin, the bones and the vessels.
    let still: [HologramFill]
    /// The right and the left lung with their airways, as they are when breathed out.
    let lungs: [[HologramFill]]
    /// The heart at rest, and all its dots as one, for the flash of each beat.
    let heart: [HologramFill]
    let heartShape: Path
    let streams: [Stream]
}

enum HeartRenderer {
    static let distance: Float = 1.65
    private static let streams = HeartModel.vessels
    // Grey skin, magenta edge, bone, then each region from its pale to its own colour.
    private static let palette: [SIMD3<Float>] = [HologramPalette.grey, HologramPalette.accent, SIMD3(0.42, 0.42, 0.47)]
        + CirculationRegion.allCases.flatMap { region in
            [simd_mix(SIMD3<Float>(0.62, 0.6, 0.66), region.rgb, SIMD3(repeating: 0.35)), region.rgb]
        }

    /// The heart's labels on the right, the lungs' on the left, each at its height.
    static func slot(_ measure: CirculationMeasure, in size: CGSize) -> CGRect {
        HologramLabel.slot(left: measure.organ == .lungs, at: CGFloat(measure.height), in: size)
    }

    /// The ventricles squeeze over the first third of each beat.
    static func squeeze(_ time: Double, rate: Double) -> Float {
        let phase = (time * rate).truncatingRemainder(dividingBy: 1)
        return phase < 0.32 ? Float(sin(.pi * phase / 0.32)) : 0
    }

    /// How lit a part is: the heart by the pulse minutes, the lungs once they have a measurement, the vessels always,
    /// so the blood is seen moving.
    private static func lit(_ region: CirculationRegion, _ vitals: CirculationVitals) -> Float {
        switch region {
        case .heart: Float(min(max(vitals.pulseShare ?? 0, 0), 1))
        case .lungs: vitals.breathing != nil || vitals.oxygen != nil ? 1 : 0
        case .arteries, .veins: 0.7
        }
    }

    /// A chosen organ stands out and the rest steps back.
    private static func focus(_ region: CirculationRegion, _ selected: CirculationMeasure?) -> Float {
        guard let chosen = selected?.organ else { return 1 }
        return region == chosen ? 1.35 : 0.4
    }

    private static func pale(_ region: CirculationRegion) -> Int { 3 + region.rawValue * 2 }
    private static func full(_ region: CirculationRegion) -> Int { 4 + region.rawValue * 2 }

    /// Vessels fade out up the neck and down the arms, where the chest ends.
    private static func fade(_ y: Float) -> Float {
        y > 1.46 ? max((1.56 - y) / 0.1, 0) : y < 1.17 ? max((y - HeartModel.bottom) / 0.19, 0.25) : 1
    }

    // MARK: Once for each pose

    static func picture(_ key: HeartPicture.Key) -> HeartPicture {
        let camera = HologramCamera(size: key.size, height: HeartModel.top - HeartModel.bottom, distance: distance,
                                    pose: key.pose, pitch: 0.1, fill: 0.92)
        let unit = Float(key.size.height) / 420
        let light = simd_normalize(SIMD3<Float>(-0.45, 0.65, 0.62))
        let heartLit = lit(.heart, key.vitals), vesselLit = lit(.arteries, key.vitals)
        let heartFocus = focus(.heart, key.selected), lungFocus = focus(.lungs, key.selected)
        // The lungs fill from the base to the oxygen saturation.
        let fill = Float(min(max(key.vitals.oxygen ?? 0, 0), 1))
        let batch = DotBatch(colors: palette.count, unit: unit, zoom: key.pose.zoom)
        var still = batch, heart = batch, lungs = [batch, batch]

        for point in HeartModel.shared.points {
            let (screen, r) = camera.project(point.position)
            let visible = camera.visibility(screen)
            guard visible > 0 else { continue }
            switch point.kind {
            case .skin:
                let normal = camera.rotate(point.normal)
                let rim = pow(1 - abs(normal.z), 3)
                let lambert = max(simd_dot(normal, light), 0)
                var alpha = 0.05 + 0.3 * pow(lambert, 1.3) * (normal.z > 0 ? 1 : 0.2) + rim * 0.38
                if point.position.y > 1.5 { alpha *= max((HeartModel.top - point.position.y) / 0.06, 0) }
                if point.position.y < 1.1 { alpha *= max((point.position.y - HeartModel.bottom) / 0.12, 0) }
                still.add(screen, color: rim > 0.42 ? 1 : 0, alpha: alpha * visible, size: 0)
            case .bone:
                let depth = 0.45 + 0.55 * min(max((r.z + 0.12) / 0.24, 0), 1)
                still.add(screen, color: 2, alpha: (0.1 + 0.2 * point.phase) * depth * (key.selected == nil ? 1 : 0.5) * visible,
                          size: 0)
            case .vessel:
                guard let region = point.region else { continue }
                let rim = pow(1 - abs(camera.rotate(point.normal).z), 2)
                let depth = 0.55 + 0.45 * min(max((r.z + 0.1) / 0.2, 0), 1)
                let alpha = (0.14 + 0.3 * rim) * depth * (0.7 + 0.8 * vesselLit) * fade(point.position.y)
                still.add(screen, color: full(region), alpha: min(alpha * focus(region, key.selected), 1) * visible, size: 0)
            case .lung:
                let rim = pow(1 - abs(camera.rotate(point.normal).z), 2)
                let depth = 0.5 + 0.5 * min(max((r.z + 0.1) / 0.2, 0), 1)
                let filled = point.phase <= fill
                let alpha = (filled ? 0.34 + 0.36 * rim : 0.06 + 0.14 * rim) * depth
                lungs[point.position.x < 0 ? 0 : 1].add(screen, color: filled ? full(.lungs) : pale(.lungs),
                                                        alpha: alpha * lungFocus * visible, size: 1)
            case .airway:
                // The windpipe's rings fainter than the fine airways, so it does not take over the middle.
                var alpha = point.normal == .zero ? (0.25 + 0.4 * point.phase) * (0.6 + 0.4 * fill)
                    : 0.1 + 0.16 * pow(1 - abs(camera.rotate(point.normal).z), 2) + 0.06 * fill
                if point.position.y > 1.46 { alpha *= max((1.56 - point.position.y) / 0.1, 0) }
                lungs[point.position.x < 0 ? 0 : 1].add(screen, color: fill > 0 ? full(.lungs) : pale(.lungs),
                                                        alpha: alpha * lungFocus * visible, size: point.phase > 0.7 ? 2 : 1)
            case .heart, .coronary:
                let normal = camera.rotate(point.normal)
                let lambert = point.normal == .zero ? 0.8 : 0.45 + 0.55 * max(simd_dot(normal, light), 0)
                let depth = 0.55 + 0.45 * min(max((r.z + 0.06) / 0.12, 0), 1)
                let alpha = point.kind == .coronary ? 0.5 + 0.4 * heartLit
                    : (0.18 + 0.32 * point.phase) * lambert * depth * (0.75 + 0.6 * heartLit)
                heart.add(screen, color: heartLit > 0 ? full(.heart) : pale(.heart), alpha: min(alpha * heartFocus, 1) * visible,
                          size: point.kind == .coronary ? 2 : 1)
            }
        }

        let beating = heart.fills(palette)
        return HeartPicture(
            key: key, camera: camera, still: still.fills(palette), lungs: lungs.map { $0.fills(palette) }, heart: beating,
            heartShape: beating.reduce(into: Path()) { $0.addPath($1.path) },
            streams: streams.enumerated().map { index, vessel in
                let length = vessel.length
                let steps = max(Int(length / 0.004), 8)
                return HeartPicture.Stream(vessel: vessel, length: length, offset: Float(index) * 0.137, line: (0...steps).map { step in
                    let position = vessel.point(Float(step) / Float(steps))
                    let (screen, _) = camera.project(position)
                    return (screen, fade(position.y) * camera.visibility(screen))
                })
            })
    }

    // MARK: Frame by frame

    /// What moves, at `time`; nil for a still picture.
    static func draw(_ context: GraphicsContext, _ picture: HeartPicture, measured: Set<CirculationMeasure>, time: Double?) {
        let (size, vitals, selected) = (picture.key.size, picture.key.vitals, picture.key.selected)
        let camera = picture.camera, zoom = picture.key.pose.zoom
        let unit = Float(size.height) / 420 * zoom
        // Beats and breaths a second, from the measurements, or a calm 66 and twelve a minute without them.
        let beatRate = min(max(vitals.restingPulse ?? 66, 36), 110) / 60
        let breathRate = min(max(vitals.breathing ?? 12, 6), 30) / 60
        let squeeze = time.map { squeeze($0, rate: beatRate) } ?? 0
        let beatPhase = Float(((time ?? 0) * beatRate).truncatingRemainder(dividingBy: 1))
        let breath = time.map { Float(0.5 - 0.5 * cos($0 * breathRate * 2 * .pi)) } ?? 0.5
        let heartLit = lit(.heart, vitals), lungsLit = lit(.lungs, vitals)
        let heartFocus = focus(.heart, selected), lungFocus = focus(.lungs, selected)

        // The heart squeezes towards its middle; each lung swells from its own middle as it breathes in.
        let heart = camera.project(HeartModel.heartCenter).0
        let beat = CGAffineTransform.scaling(1 - 0.075 * squeeze, 1 - 0.075 * squeeze, about: heart)
        let breathe = HeartModel.lungs.map { lung in
            let (center, r) = camera.project(lung.center)
            return CGAffineTransform.scaling(1 + 0.05 * breath, 1 + 0.035 * breath, about: center)
                .concatenating(CGAffineTransform(translationX: 0, y: CGFloat(0.008 * breath * camera.scale(at: r.z))))
        }

        // The glow of the heart, brighter with the pulse minutes, and a wave out of it with each beat once it has some.
        let heartColor = HologramPalette.color(CirculationRegion.heart.rgb)
        HologramLabel.glow(at: heart, radius: CGFloat(unit * (30 + 10 * squeeze)), color: heartColor,
                           strength: Double(0.12 + 0.3 * heartLit * (0.6 + 0.4 * squeeze)) * Double(min(heartFocus, 1)),
                           context: context)
        if heartLit > 0, time != nil, beatPhase < 0.7 {
            let radius = CGFloat(unit * (22 + 70 * beatPhase))
            let ring = Path(ellipseIn: CGRect(x: heart.x - radius, y: heart.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(ring, with: .color(heartColor.opacity(Double(0.45 * heartLit * min(heartFocus, 1) * (1 - beatPhase / 0.7)))),
                           lineWidth: 1.2)
        }
        level(context, picture, breathe: breathe, focus: lungFocus)
        if lungsLit > 0 {
            for lung in HeartModel.lungs {
                HologramLabel.glow(at: camera.project(lung.center).0, radius: CGFloat(unit * 46),
                                   color: HologramPalette.color(CirculationRegion.lungs.rgb),
                                   strength: Double(0.1 * lungsLit * (0.7 + 0.3 * breath)) * Double(min(lungFocus, 1)),
                                   context: context)
            }
        }

        for (lung, transform) in zip(picture.lungs, breathe) {
            var context = context
            context.concatenate(transform)
            context.fill(lung)
        }
        var beating = context
        beating.concatenate(beat)
        beating.fill(picture.heart)
        if squeeze * heartLit > 0 {
            beating.opacity = Double(0.28 * squeeze * heartLit * min(heartFocus, 1))
            beating.fill(picture.heartShape, with: .color(heartColor))
        }

        // Blood along the vessels: out through the arteries in a surge after each beat, back through the veins
        // steadily.
        var blood = DotBatch(colors: palette.count, unit: Float(size.height) / 420, zoom: zoom)
        for stream in picture.streams {
            let region = stream.vessel.region, arterial = region == .arteries
            let a = lit(region, vitals)
            let count = Int(stream.length / 0.011 * (0.35 + 0.65 * a))
            let surge = arterial ? 1 + 2.2 * squeeze : 1
            // The surge moves the whole column a little further on each beat.
            let travel = time.map { time in
                (Float(time.truncatingRemainder(dividingBy: 10_000)) * (arterial ? 0.09 : 0.05)
                    + (arterial ? Float((time * beatRate).rounded(.down).truncatingRemainder(dividingBy: 10_000)) * 0.04
                        + (1 - pow(1 - beatPhase, 2)) * 0.04 : 0)) / stream.length
            } ?? 0
            let strength = (0.35 + 0.55 * a) * min(surge, 1.6) / 1.2 * focus(region, selected)
            for k in 0..<count {
                let t = (Float(k) / Float(count) + stream.offset + travel).truncatingRemainder(dividingBy: 1)
                let (point, fade) = stream.at(t)
                blood.add(point, color: full(region), alpha: min(strength * fade, 1), size: stream.vessel.radius > 0.008 ? 3 : 2)
            }
        }
        context.fill(blood.fills(palette))

        // From each label to its part, moving with the beat or the breath; a chosen label's alone.
        for measure in CirculationMeasure.allCases where selected == nil || selected == measure {
            let (point, r) = camera.project(measure.anchor)
            let measuredNow = measured.contains(measure), chosen = selected == measure
            HologramLabel.line(from: slot(measure, in: size), in: size,
                               to: point.applying(measure.organ == .heart ? beat : breathe[measure.anchor.x < 0 ? 0 : 1]),
                               behind: r.z < -0.02, color: measuredNow ? HologramPalette.color(measure.organ.rgb) : .gray,
                               opacity: chosen ? 0.9 : measuredNow ? 0.45 : 0.2, chosen: chosen, context: context)
        }
    }

    /// The level the lungs are filled to, as a glowing surface across each, while it is below their tops.
    private static func level(_ context: GraphicsContext, _ picture: HeartPicture, breathe: [CGAffineTransform], focus: Float) {
        let fill = Float(min(max(picture.key.vitals.oxygen ?? 0, 0), 1))
        guard fill > 0.02 && fill / 0.9 < 0.92 else { return }
        let radius = CGFloat(0.9 * Float(picture.key.size.height) / 420)
        var level = Path()
        for (lung, transform) in zip(HeartModel.lungs, breathe) {
            let low = lung.center.y - lung.radii.y * 0.78
            let y = low + (fill / 0.9) * lung.radii.y * 1.78
            let across = max(1 - pow((y - lung.center.y) / lung.radii.y, 2), 0).squareRoot()
            for step in 0..<48 {
                let angle = Float(step) / 48 * 2 * .pi
                let p = SIMD3<Float>(lung.center.x + cos(angle) * lung.radii.x * across * 0.92, y,
                                     lung.center.z + sin(angle) * lung.radii.z * across * 0.92)
                if HeartModel.mediastinum.contains(where: { $0.contains(p) }) { continue }
                let point = picture.camera.project(p).0.applying(transform)
                level.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            }
        }
        context.fill(level, with: .color(HologramPalette.color(CirculationRegion.lungs.rgb).opacity(0.75 * Double(min(focus, 1)))))
    }
}

private extension CGAffineTransform {
    static func scaling(_ x: Float, _ y: Float, about center: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: CGFloat(x), y: CGFloat(y))
            .translatedBy(x: -center.x, y: -center.y)
    }
}
