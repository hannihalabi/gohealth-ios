import Foundation
import simd

/**
 Fysisk aktivitet's circulation as points, for the hologram on top of Aktivitet: a see-through chest from the neck to the
 diaphragm, with ribs, spine and collarbones, the two lungs and their airways, the heart, and the great arteries and
 veins out to the neck and arms. Built once; Foundation and simd only, so the tests can check it with swiftc. Units are
 metres: x to the body's left (the viewer's right from the front), y up from the floor, z forward.
 */
struct HeartModel {
    enum Kind: UInt8 {
        case skin, bone, lung, airway, heart, coronary, vessel
    }

    struct Point {
        var position: SIMD3<Float>
        /// Out of the surface; zero along a line.
        var normal: SIMD3<Float>
        var kind: Kind
        var region: CirculationRegion?
        /// For a lung: 0 at its base, 1 at its top; for the others a shade from 0 to 1.
        var phase: Float
    }

    /// A vessel's centre line in the direction the blood flows.
    struct Vessel {
        let path: [SIMD3<Float>]
        let radius: Float
        let region: CirculationRegion
        var length: Float {
            zip(path, path.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
        }
        func point(_ t: Float) -> SIMD3<Float> { BrainModel.curve(path, t) }
    }

    let points: [Point]
    static let shared = HeartModel()
    static let top: Float = 1.56
    static let bottom: Float = 0.98
    static let heartCenter = SIMD3<Float>(0.012, 1.215, 0.032)
    /// The whole chest, turned a little so the heart's front shows.
    static let resting = HologramPose(yaw: -0.3, center: [0.01, (top + bottom) / 2, 0], zoom: 1)

    // MARK: Shapes

    static let skin: [Ellipsoid] = [
        Ellipsoid(center: [0, 1.535, -0.005], radii: [0.058, 0.10, 0.06]),
        Ellipsoid(center: [0, 1.42, -0.015], radii: [0.205, 0.075, 0.095]),
        Ellipsoid(center: [0.195, 1.39, 0], radii: [0.066, 0.076, 0.07]),
        Ellipsoid(center: [-0.195, 1.39, 0], radii: [0.066, 0.076, 0.07]),
        Ellipsoid(center: [0.216, 1.21, 0], radii: [0.05, 0.15, 0.055]),
        Ellipsoid(center: [-0.216, 1.21, 0], radii: [0.05, 0.15, 0.055]),
        Ellipsoid(center: [0, 1.25, 0], radii: [0.165, 0.19, 0.112]),
        Ellipsoid(center: [0, 1.05, 0.01], radii: [0.145, 0.13, 0.105]),
        // The upper ribs, which fill out the chest under the collarbones.
        Ellipsoid(center: [0, 1.355, -0.01], radii: [0.172, 0.095, 0.108]),
    ]
    static var thorax: Ellipsoid { skin[6] }

    /// The right lung (on the body's right, so at negative x) and the left, which is smaller and leaves room for the heart.
    static let lungs: [Ellipsoid] = [
        Ellipsoid(center: [-0.076, 1.285, -0.008], radii: [0.069, 0.12, 0.078]),
        Ellipsoid(center: [0.078, 1.276, -0.012], radii: [0.065, 0.115, 0.075]),
    ]
    /// The middle of the chest between the lungs: the heart and, above it, the windpipe and the great vessels.
    static let mediastinum: [Ellipsoid] = [
        Ellipsoid(center: [0.012, 1.215, 0.03], radii: [0.072, 0.085, 0.068]),
        Ellipsoid(center: [0, 1.34, 0.0], radii: [0.034, 0.08, 0.05]),
    ]

    /// The heart's four chambers: the ventricles tilted so the tip points left, down and forward.
    static let chambers: [OrientedEllipsoid] = {
        let tilt = OrientedEllipsoid.rotationZ(0.7) * OrientedEllipsoid.rotationX(-0.35)
        return [
            OrientedEllipsoid(center: [0.03, 1.195, 0.035], radii: [0.034, 0.058, 0.036], axes: tilt),
            OrientedEllipsoid(center: [0.005, 1.20, 0.055], radii: [0.032, 0.05, 0.028], axes: tilt),
            OrientedEllipsoid(center: [-0.035, 1.235, 0.03], radii: [0.027, 0.032, 0.027]),
            OrientedEllipsoid(center: [0.015, 1.25, -0.015], radii: [0.03, 0.022, 0.026]),
        ]
    }()

    /// The great arteries from the heart: the aorta over its arch and down, and the branches to the neck and arms.
    static let arteries: [Vessel] = [
        Vessel(path: [[0.012, 1.245, 0.035], [0.008, 1.29, 0.035], [0.0, 1.335, 0.02], [0.02, 1.348, -0.01],
                      [0.04, 1.325, -0.045], [0.035, 1.25, -0.06], [0.025, 1.10, -0.055], [0.02, 0.96, -0.05]],
               radius: 0.011, region: .arteries),
        Vessel(path: [[0.0, 1.338, 0.02], [-0.018, 1.37, 0.02], [-0.026, 1.45, 0.022], [-0.028, 1.56, 0.022],
                      [-0.028, 1.585, 0.02]], radius: 0.0055, region: .arteries),
        Vessel(path: [[-0.018, 1.37, 0.02], [-0.06, 1.39, 0.015], [-0.13, 1.40, 0.005], [-0.19, 1.37, 0.0],
                      [-0.215, 1.30, 0.005], [-0.22, 1.12, 0.01]], radius: 0.005, region: .arteries),
        Vessel(path: [[0.012, 1.345, 0.01], [0.02, 1.40, 0.018], [0.027, 1.50, 0.022], [0.028, 1.585, 0.02]],
               radius: 0.0055, region: .arteries),
        Vessel(path: [[0.03, 1.345, -0.02], [0.06, 1.38, -0.005], [0.13, 1.40, 0.0], [0.19, 1.37, 0.0],
                      [0.215, 1.30, 0.005], [0.22, 1.12, 0.01]], radius: 0.005, region: .arteries),
    ]

    /// The great veins back to the heart: from the neck and arms into the superior vena cava, and from below the
    /// inferior vena cava.
    static let veins: [Vessel] = [
        Vessel(path: [[-0.05, 1.585, 0.0], [-0.048, 1.50, 0.005], [-0.045, 1.39, 0.012], [-0.038, 1.345, 0.02]],
               radius: 0.007, region: .veins),
        Vessel(path: [[-0.212, 1.12, -0.005], [-0.205, 1.31, -0.01], [-0.17, 1.375, -0.008], [-0.10, 1.385, 0.0],
                      [-0.045, 1.385, 0.012]], radius: 0.006, region: .veins),
        Vessel(path: [[0.05, 1.585, 0.0], [0.048, 1.50, 0.005], [0.045, 1.375, 0.015]], radius: 0.007, region: .veins),
        Vessel(path: [[0.212, 1.12, -0.005], [0.205, 1.31, -0.01], [0.17, 1.375, -0.008], [0.10, 1.385, 0.0],
                      [0.045, 1.375, 0.015]], radius: 0.006, region: .veins),
        Vessel(path: [[0.045, 1.375, 0.015], [0.0, 1.36, 0.03], [-0.038, 1.345, 0.02]], radius: 0.007, region: .veins),
        Vessel(path: [[-0.038, 1.345, 0.02], [-0.036, 1.30, 0.028], [-0.035, 1.26, 0.03]], radius: 0.01, region: .veins),
        Vessel(path: [[-0.025, 0.96, -0.03], [-0.028, 1.12, -0.005], [-0.03, 1.20, 0.02]], radius: 0.011, region: .veins),
    ]

    /// The heart's own arteries over its surface.
    static let coronaries: [[SIMD3<Float>]] = [
        [[0.012, 1.25, 0.068], [0.03, 1.215, 0.078], [0.05, 1.18, 0.078], [0.066, 1.155, 0.066]],
        [[0.018, 1.245, 0.055], [0.045, 1.235, 0.04], [0.062, 1.215, 0.012], [0.06, 1.19, -0.012]],
        [[-0.004, 1.248, 0.062], [-0.03, 1.232, 0.06], [-0.05, 1.205, 0.04], [-0.05, 1.175, 0.015]],
    ]

    static var vessels: [Vessel] { arteries + veins }

    // MARK: Building

    init() {
        var random = SplitMix(seed: 0x6865_6172)
        var points: [Point] = []
        points.reserveCapacity(10_000)
        let thorax = Self.thorax

        // The skin, one smooth outline over neck, shoulders, chest and the top of the belly.
        for (index, shape) in Self.skin.enumerated() {
            let others = Self.skin.enumerated().filter { $0.offset != index }.map(\.element)
            for (position, normal) in shape.surface(count: Int(shape.area * 3_400)) {
                guard position.y > Self.bottom, position.y < Self.top,
                      !others.contains(where: { $0.contains(position, margin: 0.995) }) else { continue }
                points.append(Point(position: position, normal: normal, kind: .skin, region: nil, phase: 1))
            }
        }

        // Ribs from the spine round to the front, sloping down, with the breastbone, the collarbones and the spine.
        for side: Float in [-1, 1] {
            for rib in 0..<10 {
                let y = 1.40 - Float(rib) * 0.031
                let span: Float = rib < 7 ? 0.86 : 0.86 - Float(rib - 6) * 0.1
                for step in 0..<60 {
                    let angle = Float(step) / 59 * .pi * span
                    let height = y - 0.055 * angle / .pi
                    let across = max(1 - pow((height - thorax.center.y) / thorax.radii.y, 2), 0).squareRoot() * 0.96
                    let position = SIMD3<Float>(side * thorax.radii.x * across * sin(angle), height,
                                                -thorax.radii.z * across * cos(angle))
                    points.append(Point(position: position, normal: .zero, kind: .bone, region: nil, phase: 0.6))
                }
            }
            for step in 0..<34 {
                let t = Float(step) / 33
                let position = SIMD3<Float>(side * (0.02 + 0.15 * t), 1.405 + 0.02 * t, 0.09 - 0.075 * t)
                points.append(Point(position: position, normal: .zero, kind: .bone, region: nil, phase: 0.8))
            }
        }
        for step in 0..<46 {
            let t = Float(step) / 45
            points.append(Point(position: [0, 1.395 - 0.22 * t, thorax.radii.z * 0.95], normal: .zero, kind: .bone,
                                region: nil, phase: 0.8))
        }
        for vertebra in 0..<22 {
            let y = Self.top - 0.012 - Float(vertebra) * 0.03
            for _ in 0..<9 {
                let jitter = SIMD3<Float>(random.next(-0.014, 0.014), random.next(-0.008, 0.008), random.next(-0.01, 0.01))
                points.append(Point(position: [0, y, -0.088] + jitter, normal: .zero, kind: .bone, region: nil, phase: 1))
            }
        }

        // The lungs: rounded on the outside, hollowed where the heart and the great vessels lie, flatter over the
        // diaphragm. Their phase is the height, for filling them from the base.
        for (index, lung) in Self.lungs.enumerated() {
            for (point, normal) in lung.surface(count: Int(lung.area * 10_500)) {
                var position = point
                let floor = lung.center.y - 0.06
                if position.y < floor { position.y = floor + (position.y - floor) * 0.55 }
                guard !Self.mediastinum.contains(where: { $0.contains(position) }),
                      !Self.chambers.contains(where: { $0.contains(position, margin: 1.4) }) else { continue }
                let lobe = 0.5 + 0.5 * sin(position.y * 160 + position.z * 60 + Float(index) * 2)
                let height = (position.y - (lung.center.y - lung.radii.y * 0.78)) / (lung.radii.y * 1.78)
                points.append(Point(position: position, normal: normal, kind: .lung, region: .lungs,
                                    phase: min(max(height, 0), 1) * 0.9 + lobe * 0.1))
            }
        }

        // The airways: the windpipe, the two main bronchi and four branchings in each lung.
        var airway: [(SIMD3<Float>, SIMD3<Float>, Int)] = [([0, 1.60, 0.035], [0, 1.335, 0.012], 0)]
        for (side, lung) in zip([Float(-1), 1], Self.lungs) {
            let end = SIMD3<Float>(side * 0.052, 1.30, 0.0)
            airway.append(([0, 1.335, 0.012], end, 1))
            var tips: [(SIMD3<Float>, SIMD3<Float>, Float)] = [(end, simd_normalize(end - [0, 1.335, 0.012]), 0.045)]
            for depth in 2...5 {
                var next: [(SIMD3<Float>, SIMD3<Float>, Float)] = []
                for (start, direction, length) in tips {
                    for turn: Float in [-1, 1] {
                        let spread = random.next(0.35, 0.6) * turn
                        var heading = simd_normalize(OrientedEllipsoid.rotationZ(spread) * direction
                                                     + [0, random.next(-0.3, 0.1), random.next(-0.35, 0.35)])
                        if depth == 2 { heading = simd_normalize(heading + [0, turn * 0.5, 0]) }
                        var stop = start + heading * length
                        if !lung.contains(stop, margin: 0.85) { stop = start + heading * length * 0.5 }
                        guard lung.contains(stop, margin: 0.95) else { continue }
                        airway.append((start, stop, depth))
                        next.append((stop, heading, length * random.next(0.68, 0.8)))
                    }
                }
                tips = next
            }
        }
        for (start, stop, depth) in airway {
            // The windpipe and the main bronchi as tubes ringed with cartilage, the smaller airways as lines.
            let radius: Float = depth == 0 ? 0.0085 : depth == 1 ? 0.006 : 0
            let steps = max(Int(simd_distance(start, stop) / (radius > 0 ? 0.005 : 0.0032)), 2)
            let forward = simd_normalize(stop - start)
            let side = simd_normalize(simd_cross(forward, abs(forward.y) < 0.9 ? [0, 1, 0] : [1, 0, 0]))
            let up = simd_cross(forward, side)
            for step in 0...steps {
                let center = simd_mix(start, stop, SIMD3(repeating: Float(step) / Float(steps)))
                guard radius > 0 else {
                    points.append(Point(position: center, normal: .zero, kind: .airway, region: .lungs,
                                        phase: 1 - Float(depth) / 6))
                    continue
                }
                for k in 0..<7 {
                    let angle = Float(k) / 7 * 2 * .pi
                    let normal = side * cos(angle) + up * sin(angle)
                    points.append(Point(position: center + normal * radius, normal: normal, kind: .airway,
                                        region: .lungs, phase: 1))
                }
            }
        }

        // The heart: the chambers' outline, and its own arteries over it.
        for (index, chamber) in Self.chambers.enumerated() {
            let others = Self.chambers.enumerated().filter { $0.offset != index }.map(\.element)
            for (position, normal) in chamber.surface(count: Int(chamber.area * 40_000)) {
                guard !others.contains(where: { $0.contains(position, margin: 0.99) }) else { continue }
                let muscle = 0.6 + 0.4 * sin(position.y * 220 + position.x * 140)
                points.append(Point(position: position, normal: normal, kind: .heart, region: .heart, phase: muscle))
            }
        }
        for path in Self.coronaries {
            for step in 0..<40 {
                points.append(Point(position: BrainModel.curve(path, Float(step) / 39), normal: .zero, kind: .coronary,
                                    region: .heart, phase: 1))
            }
        }

        // The vessels as thin tubes.
        for vessel in Self.vessels {
            let steps = Int(vessel.length / 0.0058)
            let ring = vessel.radius > 0.008 ? 6 : 4
            for step in 0...steps {
                let t = Float(step) / Float(steps)
                let center = vessel.point(t)
                let ahead = vessel.point(min(t + 0.01, 1)) - vessel.point(max(t - 0.01, 0))
                let forward = simd_length(ahead) > 0 ? simd_normalize(ahead) : [0, 1, 0]
                let side = simd_normalize(simd_cross(forward, abs(forward.y) < 0.9 ? [0, 1, 0] : [1, 0, 0]))
                let up = simd_cross(forward, side)
                for k in 0..<ring {
                    let angle = (Float(k) + (step % 2 == 0 ? 0 : 0.5)) / Float(ring) * 2 * .pi
                    let normal = side * cos(angle) + up * sin(angle)
                    points.append(Point(position: center + normal * vessel.radius, normal: normal, kind: .vessel,
                                        region: vessel.region, phase: t))
                }
            }
        }
        self.points = points
    }
}

/// An ellipsoid turned by `axes`, for the heart's tilted chambers.
struct OrientedEllipsoid {
    let center: SIMD3<Float>
    let radii: SIMD3<Float>
    var axes = matrix_identity_float3x3

    func contains(_ point: SIMD3<Float>, margin: Float = 1) -> Bool {
        let local = axes.transpose * (point - center) / radii
        return simd_length_squared(local) < margin
    }

    var area: Float { Ellipsoid(center: center, radii: radii).area }

    func surface(count: Int) -> [(SIMD3<Float>, SIMD3<Float>)] {
        Ellipsoid(center: .zero, radii: radii).surface(count: count).map { position, normal in
            (center + axes * position, simd_normalize(axes * normal))
        }
    }

    static func rotationX(_ angle: Float) -> simd_float3x3 {
        let (s, c) = (sin(angle), cos(angle))
        return simd_float3x3(columns: ([1, 0, 0], [0, c, s], [0, -s, c]))
    }

    static func rotationZ(_ angle: Float) -> simd_float3x3 {
        let (s, c) = (sin(angle), cos(angle))
        return simd_float3x3(columns: ([c, s, 0], [-s, c, 0], [0, 0, 1]))
    }
}

/// The parts of the circulation in the model, each with its own colour.
enum CirculationRegion: Int, CaseIterable, Identifiable, Hashable {
    case heart, lungs, arteries, veins

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .heart: "Hjärta"
        case .lungs: "Lungor"
        case .arteries: "Artärer"
        case .veins: "Vener"
        }
    }

    /// Red heart, plum lungs, orange arteries and blue veins.
    var rgb: SIMD3<Float> {
        switch self {
        case .heart: [0.86, 0.25, 0.33]
        case .lungs: [0.62, 0.18, 0.40]
        case .arteries: [0.84, 0.40, 0.16]
        case .veins: [0.16, 0.40, 0.80]
        }
    }
}

/**
 What the circulation hologram shows, each as a label pointing at its part. The heart's on the right, from the ceiling
 to the floor: the highest pulse today, the pulse minutes, HRV and the resting pulse. The lungs' on the left: the
 breathing rate, VO₂ max and the oxygen saturation.
 */
enum CirculationMeasure: Int, CaseIterable, Identifiable, Hashable {
    case maxPulse, pulseMinutes, hrv, restingPulse, breathing, vo2Max, oxygen

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .maxPulse: "Maxpuls"
        case .pulseMinutes: "Pulsminuter"
        case .hrv: "HRV"
        case .restingPulse: "Vilopuls"
        case .breathing: "AF i snitt"
        case .vo2Max: "VO₂ max"
        case .oxygen: "SpO₂"
        }
    }

    /// The organ it belongs to, for its colour.
    var organ: CirculationRegion {
        switch self {
        case .maxPulse, .pulseMinutes, .hrv, .restingPulse: .heart
        case .breathing, .vo2Max, .oxygen: .lungs
        }
    }

    /// Where its label points, in the model: the heart's base where the aorta leaves it, its front, the sinus node
    /// that sets each beat, its tip; the windpipe; high and low in the lung on the label's side.
    var anchor: SIMD3<Float> {
        switch self {
        case .maxPulse: [0.008, 1.245, 0.036]
        case .pulseMinutes: [0.02, 1.205, 0.072]
        case .hrv: [-0.036, 1.255, 0.038]
        case .restingPulse: [0.062, 1.158, 0.05]
        case .breathing: [0, 1.455, 0.025]
        case .vo2Max: [-0.059, 1.351, 0.054]
        case .oxygen: [-0.062, 1.243, 0.063]
        }
    }

    /// How the hologram is seen while its label is chosen: the heart, or the lungs, in the middle and closer, turned so
    /// that the point the label names faces the viewer.
    var pose: HologramPose {
        let heart: SIMD3<Float> = [0.012, 1.212, 0.03]
        return switch self {
        case .maxPulse: HologramPose(yaw: -0.15, center: heart + [0, 0.014, 0], zoom: 2.1)
        case .pulseMinutes: HologramPose(yaw: -0.3, center: heart, zoom: 2.1)
        case .hrv: HologramPose(yaw: 0.45, center: heart + [0, 0.008, 0], zoom: 2.1)
        case .restingPulse: HologramPose(yaw: -0.6, center: heart + [0, -0.008, 0], zoom: 2.1)
        case .breathing: HologramPose(yaw: 0.15, center: [0, 1.335, 0], zoom: 1.25)
        case .vo2Max: HologramPose(yaw: 0.25, center: [0, 1.28, 0], zoom: 1.25)
        case .oxygen: HologramPose(yaw: 0.25, center: [0, 1.28, 0], zoom: 1.25)
        }
    }

    /// Where its label sits, as a share of the height down the hologram: the heart's on the right, the lungs' on the
    /// left.
    var height: Double {
        switch self {
        case .maxPulse: 0.2
        case .pulseMinutes: 0.4
        case .hrv: 0.6
        case .restingPulse: 0.8
        case .breathing: 0.14
        case .vo2Max: 0.38
        case .oxygen: 0.62
        }
    }
}
