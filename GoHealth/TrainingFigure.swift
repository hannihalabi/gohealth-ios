import SwiftUI
import simd

/**
 The figure that shows an exercise, in the same dots as the holograms: grey, with the muscles that work in the accent
 colour and the weights in their own. A dot behind another part of the body is all but gone, so the pose is read at a
 glance. Only what is on screen moves, thirty times a second at most.
 */
struct TrainingFigure: View {
    let exercise: HomeExercise
    /// False for a still picture, as in a list.
    var moves = true
    /// Fewer dots for a small picture.
    var isSmall = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var start = Date.now

    var body: some View {
        let isMoving = moves && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isMoving || !isVisible)) { timeline in
            Canvas { context, size in
                let pose = isMoving ? exercise.pose(at: timeline.date.timeIntervalSince(start)) : exercise.still
                FigureRenderer.draw(pose, of: exercise, isSmall: isSmall, in: size, context: context)
            }
        }
        .onScreen($isVisible)
        .accessibilityElement()
        .accessibilityLabel(exercise.title)
        .accessibilityAddTraits(.isImage)
    }
}

/// The dots on the body, each on its part; the same for every pose.
struct FigureModel {
    struct Dot {
        /// The bone it sits on, how far along it and which way out from it.
        let bone: Int
        let along: Float
        let out: SIMD2<Float>
        /// The half axes there, across and in depth.
        let radii: SIMD2<Float>
    }

    /// A part of the body between two joints, or a weight.
    struct Bone {
        let part: FigurePart?
        /// The half axes at the start, the middle and the end.
        let radii: [SIMD2<Float>]
        let dots: Int
    }

    static let bones: [Bone] = {
        func round(_ part: FigurePart?, _ a: Float, _ m: Float, _ b: Float, _ dots: Int) -> Bone {
            Bone(part: part, radii: [SIMD2(a, a), SIMD2(m, m), SIMD2(b, b)], dots: dots)
        }
        let sides = [
            round(.shoulders, 0.058, 0.066, 0.052, 46), round(.upperArms, 0.050, 0.048, 0.037, 86),
            round(.forearms, 0.038, 0.037, 0.025, 74), round(.forearms, 0.028, 0.036, 0.024, 26),
            round(.thighs, 0.082, 0.078, 0.050, 170), round(.shins, 0.050, 0.055, 0.032, 120),
            Bone(part: .feet, radii: [SIMD2(0.034, 0.036), SIMD2(0.042, 0.032), SIMD2(0.034, 0.018)], dots: 50)
        ]
        return [
            Bone(part: .hips, radii: [SIMD2(0.110, 0.092), SIMD2(0.165, 0.112), SIMD2(0.140, 0.098)], dots: 150),
            Bone(part: .core, radii: [SIMD2(0.140, 0.098), SIMD2(0.128, 0.090), SIMD2(0.148, 0.100)], dots: 130),
            Bone(part: .chest, radii: [SIMD2(0.148, 0.100), SIMD2(0.176, 0.112), SIMD2(0.120, 0.070)], dots: 210),
            round(.head, 0.052, 0.050, 0.050, 40),
            Bone(part: .head, radii: [SIMD2(0.052, 0.062), SIMD2(0.084, 0.098), SIMD2(0.058, 0.068)], dots: 130)
        ] + sides + sides
    }()

    /// Where each bone is in a pose.
    static func ends(_ j: FigureJoints) -> [(SIMD3<Float>, SIMD3<Float>)] {
        let waist = j.pelvis + j.up * 0.07
        let skull = simd_normalize(j.head - j.neck)
        var ends = [(j.pelvis - j.up * 0.09, waist), (waist, j.chest - j.up * 0.04), (j.chest - j.up * 0.04, j.neck),
                    (j.neck - j.up * 0.02, j.neck + skull * 0.07), (j.head - skull * 0.105, j.head + skull * 0.115)]
        for side in 0..<2 {
            let hand = simd_normalize(j.hands[side] - j.elbows[side])
            let arm = simd_normalize(j.elbows[side] - j.shoulders[side])
            ends += [(j.shoulders[side] - arm * 0.05, j.shoulders[side] + arm * 0.09), (j.shoulders[side], j.elbows[side]),
                     (j.elbows[side], j.hands[side]), (j.hands[side] - hand * 0.02, j.hands[side] + hand * 0.075),
                     (j.hips[side], j.knees[side]), (j.knees[side], j.ankles[side]),
                     (j.ankles[side] - SIMD3(0, 0.02, 0) - (j.toes[side] - j.ankles[side]) * 0.35, j.toes[side])]
        }
        return ends
    }

    /// Which way each bone's width goes: across the body, or for the limbs a way they hardly ever point.
    static func across(_ bone: Int) -> SIMD3<Float> {
        guard bone >= 5 else { return [1, 0, 0] }
        let isArm = (bone - 5) % 7 < 4
        guard isArm else { return [1, 0, 0] }
        return bone < 12 ? [0.55, 0.45, -0.70] : [-0.55, 0.45, -0.70]
    }

    let dots: [Dot]

    static let full = FigureModel(every: 1), small = FigureModel(every: 2)

    private init(every step: Int) {
        let golden = Float.pi * (3 - Float(5).squareRoot())
        dots = Self.bones.indices.flatMap { index -> [Dot] in
            let bone = Self.bones[index], count = bone.dots / step
            return (0..<count).map { place in
                let along = (Float(place) + 0.5) / Float(count), angle = Float(place) * golden
                return Dot(bone: index, along: along, out: SIMD2(cos(angle), sin(angle)), radii: Self.radii(bone, at: along))
            }
        }
    }

    /// Smooth through the three measures, and rounded off at both ends.
    static func radii(_ bone: Bone, at t: Float) -> SIMD2<Float> {
        let (a, m, b) = (bone.radii[0], bone.radii[1], bone.radii[2])
        let control = 2 * m - (a + b) / 2, s = 1 - t
        let width = s * s * a + 2 * s * t * control + t * t * b
        let edge = min(t, 1 - t) / 0.14
        return width * (edge < 1 ? (1 - (1 - edge) * (1 - edge) * 0.75).squareRoot() : 1)
    }
}

enum FigureRenderer {
    private static let palette: [SIMD3<Float>] = [HologramPalette.grey, HologramPalette.accent, SIMD3(0.07, 0.47, 0.60)]
    static let gear = HologramPalette.color(palette[2])

    /// The camera that holds the whole movement, for every exercise and shape of picture.
    static func camera(_ exercise: HomeExercise, in size: CGSize) -> HologramCamera {
        let box = Fit.all[exercise] ?? Fit(low: [-0.5, 0], high: [0.5, 1.8])
        let middle = (box.low + box.high) / 2, extent = box.high - box.low
        let shape = Float(size.height / max(size.width, 1))
        let pose = HologramPose(yaw: exercise.yaw, center: [middle.x * cos(exercise.yaw), middle.y, middle.x * sin(exercise.yaw)], zoom: 1)
        return HologramCamera(size: size, height: max(extent.y, extent.x * shape), distance: 6, pose: pose, pitch: 0.12, fill: 0.92)
    }

    /// How wide and high the movement is, seen from its side.
    private struct Fit {
        var low: SIMD2<Float>
        var high: SIMD2<Float>

        static let all: [HomeExercise: Fit] = Dictionary(uniqueKeysWithValues: HomeExercise.allCases.map { exercise in
            var fit = Fit(low: [10, -0.03], high: [-10, 0.3])
            for step in 0..<16 {
                let joints = FigureJoints(exercise.pose(at: exercise.period * Double(step) / 16))
                let points = joints.shoulders + joints.hands + joints.elbows + joints.knees + joints.toes + joints.ankles + [joints.head, joints.pelvis]
                for point in points {
                    let x = point.x * cos(exercise.yaw) + point.z * sin(exercise.yaw)
                    fit.low = simd_min(fit.low, SIMD2(x - 0.13, point.y - 0.05))
                    fit.high = simd_max(fit.high, SIMD2(x + 0.13, point.y + 0.13))
                }
            }
            return (exercise, fit)
        })
    }

    /// A round part in the way of what is behind it: a bone, or a weight.
    private struct Blocker {
        let a: SIMD3<Float>
        let b: SIMD3<Float>
        let radius: Float

        func hides(_ p: SIMD3<Float>) -> Bool {
            let line = SIMD2(b.x - a.x, b.y - a.y), from = SIMD2(p.x - a.x, p.y - a.y)
            let length = simd_length_squared(line)
            let t = length > 0 ? min(max(simd_dot(from, line) / length, 0), 1) : 0
            return simd_length_squared(from - line * t) < radius * radius * 0.86 && a.z + (b.z - a.z) * t > p.z + radius * 0.6
        }
    }

    static func draw(_ pose: FigurePose, of exercise: HomeExercise, isSmall: Bool, in size: CGSize, context: GraphicsContext) {
        let camera = camera(exercise, in: size)
        let joints = FigureJoints(pose)
        let ends = FigureModel.ends(joints)
        let unit = camera.scale(at: 0) / 210
        var batch = DotBatch(colors: palette.count, unit: max(unit, isSmall ? 0.62 : 0.7))
        floor(under: joints, camera: camera, size: size, context: context)

        let weights = weights(exercise.load, joints)
        var blockers = zip(ends, FigureModel.bones).map { ends, bone in
            Blocker(a: camera.rotate(ends.0 - camera.pose.center), b: camera.rotate(ends.1 - camera.pose.center),
                    radius: (bone.radii[1].x + bone.radii[1].y) / 2)
        }
        blockers += weights.map { Blocker(a: camera.rotate($0.a - camera.pose.center), b: camera.rotate($0.b - camera.pose.center), radius: $0.radius) }

        func add(_ point: SIMD3<Float>, _ normal: SIMD3<Float>, color: Int, bone: Int, strength: Float) {
            let (place, r) = camera.project(point)
            let facing = camera.rotate(normal).z
            // The far side of a part is not seen at all, and the edge of it is drawn the clearest.
            guard facing > -0.15 else { return }
            let hidden = blockers.indices.contains { $0 != bone && blockers[$0].hides(r) }
            let edge = 1 - max(facing, 0)
            batch.add(place, color: color, alpha: (hidden ? 0.05 : 0.40 + 0.55 * edge) * strength, size: hidden ? 0 : edge > 0.55 ? 2 : 1)
        }

        let works = exercise.works
        let bases = ends.indices.map { index in basis(ends[index], across: FigureModel.across(index)) }
        for dot in (isSmall ? FigureModel.small : .full).dots {
            let (a, b) = ends[dot.bone], (side, depth) = bases[dot.bone]
            let normal = simd_normalize(side * dot.out.x / dot.radii.x + depth * dot.out.y / dot.radii.y)
            let point = a + (b - a) * dot.along + side * (dot.out.x * dot.radii.x) + depth * (dot.out.y * dot.radii.y)
            let isLit = FigureModel.bones[dot.bone].part.map(works.contains) ?? false
            add(point, normal, color: isLit ? 1 : 0, bone: dot.bone, strength: isLit ? 1 : 0.8)
        }
        for (index, weight) in weights.enumerated() {
            for (point, normal) in weight.surface(isSmall ? 2 : 1) {
                add(point, normal, color: 2, bone: FigureModel.bones.count + index, strength: 1)
            }
        }
        context.fill(batch.fills(palette))
    }

    /// Two ways out from a bone, at right angles to it.
    private static func basis(_ ends: (SIMD3<Float>, SIMD3<Float>), across: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
        let along = simd_normalize(ends.1 - ends.0)
        let side = simd_normalize(across - along * simd_dot(across, along))
        return (side, simd_cross(along, side))
    }

    /// The floor: a soft shadow under the body and a few dots around it.
    private static func floor(under joints: FigureJoints, camera: HologramCamera, size: CGSize, context: GraphicsContext) {
        let points = joints.ankles + joints.knees + [joints.pelvis, joints.head]
        let xs = points.map { camera.project(SIMD3($0.x, 0, $0.z)).0.x }
        guard let low = xs.min(), let high = xs.max() else { return }
        let y = camera.project(SIMD3(joints.pelvis.x, 0, 0)).0.y
        let reach = CGFloat(camera.scale(at: 0)) * 0.24
        let width = high - low + reach * 2, height = width * 0.13 + reach * 0.2
        let rect = CGRect(x: (low + high - width) / 2, y: y - height / 2, width: width, height: height)
        var flat = context
        flat.translateBy(x: rect.midX, y: rect.midY)
        flat.scaleBy(x: 1, y: height / width)
        let radius = width / 2
        flat.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: width, height: width)), with: .radialGradient(
            Gradient(colors: [.black.opacity(0.13), .black.opacity(0.05), .clear]), center: .zero, startRadius: 0, endRadius: radius))
    }

    // MARK: Weights

    /// A round piece of a weight between two points.
    private struct Weight {
        let a: SIMD3<Float>
        let b: SIMD3<Float>
        let radius: Float
        let dots: Int
        var isBall = false

        func surface(_ step: Int) -> [(SIMD3<Float>, SIMD3<Float>)] {
            if isBall { return Ellipsoid(center: a, radii: SIMD3(repeating: radius)).surface(count: dots / step) }
            let (side, depth) = basis((a, b), across: abs(simd_normalize(b - a).x) > 0.8 ? [0, 1, 0] : [1, 0, 0])
            let golden = Float.pi * (3 - Float(5).squareRoot())
            return (0..<dots / step).map { index in
                let along = (Float(index) + 0.5) * Float(step) / Float(dots), angle = Float(index) * golden
                let normal = side * cos(angle) + depth * sin(angle)
                return (a + (b - a) * along + normal * radius, normal)
            }
        }
    }

    private static func weights(_ load: TrainingLoad, _ joints: FigureJoints) -> [Weight] {
        /// The palm, a little past the wrist.
        func palm(_ side: Int) -> SIMD3<Float> {
            joints.hands[side] + simd_normalize(joints.hands[side] - joints.elbows[side]) * 0.045
        }
        func dumbbell(_ middle: SIMD3<Float>, _ along: SIMD3<Float>, _ size: Float = 1) -> [Weight] {
            let way = along * size
            return [Weight(a: middle - way * 0.06, b: middle + way * 0.06, radius: 0.013, dots: 16),
                    Weight(a: middle - way * 0.125, b: middle - way * 0.055, radius: 0.048 * size, dots: 64),
                    Weight(a: middle + way * 0.055, b: middle + way * 0.125, radius: 0.048 * size, dots: 64)]
        }
        func kettlebell(_ grip: SIMD3<Float>, _ way: SIMD3<Float>) -> [Weight] {
            let ball = grip + way * 0.135
            let across = basis((grip, ball), across: [1, 0, 0]).0
            let corners = [grip - across * 0.045, grip + across * 0.045]
            return [Weight(a: ball, b: ball, radius: 0.088, dots: 150, isBall: true),
                    Weight(a: corners[0], b: corners[1], radius: 0.014, dots: 16),
                    Weight(a: corners[0], b: ball - across * 0.05, radius: 0.013, dots: 14),
                    Weight(a: corners[1], b: ball + across * 0.05, radius: 0.013, dots: 14)]
        }
        let middle = (palm(0) + palm(1)) / 2
        switch load {
        case .none: return []
        case .dumbbells(let across):
            return (0..<2).flatMap { dumbbell(palm($0), across ? [1, 0, 0] : [0, 0, 1]) }
        case .dumbbellAtChest: return dumbbell(middle - joints.up * 0.03 + joints.front * 0.02, joints.up, 1.15)
        case .kettlebellAtChest: return kettlebell(middle + joints.up * 0.02, -joints.up)
        case .kettlebell:
            let shoulders = (joints.shoulders[0] + joints.shoulders[1]) / 2
            return kettlebell(middle, simd_normalize(middle - shoulders))
        case .kettlebellInLeft(let overhead):
            // Over the head it rests on the outside of the arm.
            return kettlebell(palm(0), overhead ? simd_normalize(SIMD3(0.8, -0.35, -0.35)) : [0, -1, 0])
        }
    }
}
