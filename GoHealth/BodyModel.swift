import Foundation
import simd

/**
 Fysisk aktivitet's body as points, for the hologram on top of Aktivitet: a grey figure like the avatar on Hem, see-through,
 walking in place. Its parts light up as the day's goals fill: the heart for Pulsminuter, the arms, shoulders and chest
 for Träning, a glow in the middle for Energi, the legs for Steg and a track around the feet for Distans. Built once;
 Foundation and simd only, so the tests can check it with swiftc. Units are metres: x to the figure's left as seen from
 the front, y up from the floor, z forward.
 */
struct BodyModel {
    /// The parts that move with a joint as the figure walks.
    enum Segment: Int, CaseIterable {
        case torso, upperArmLeft, upperArmRight, forearmLeft, forearmRight, thighLeft, thighRight, calfLeft, calfRight

        /// The joint it turns about, and the segment it hangs from.
        var joint: (pivot: SIMD3<Float>, parent: Segment?) {
            switch self {
            case .torso: ([0, 0.92, 0], nil)
            case .upperArmLeft: ([0.20, 1.40, 0], .torso)
            case .upperArmRight: ([-0.20, 1.40, 0], .torso)
            case .forearmLeft: ([0.225, 1.11, 0], .upperArmLeft)
            case .forearmRight: ([-0.225, 1.11, 0], .upperArmRight)
            case .thighLeft: ([0.09, 0.92, 0], .torso)
            case .thighRight: ([-0.09, 0.92, 0], .torso)
            case .calfLeft: ([0.09, 0.50, 0], .thighLeft)
            case .calfRight: ([-0.09, 0.50, 0], .thighRight)
            }
        }
    }

    enum Kind: UInt8 {
        case skin
        /// The heart, a small cloud in the chest.
        case heart
        /// Energy rising in the middle of the body.
        case ember
        /// The track around the feet.
        case track
    }

    struct Point {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var segment: Segment
        var kind: Kind
        var region: BodyRegion?
        /// 0 to 1: where along the track, or a random phase for the embers.
        var phase: Float
    }

    struct Shape {
        let ellipsoid: Ellipsoid
        let segment: Segment
        let region: BodyRegion?
    }

    let points: [Point]
    static let shared = BodyModel()
    static let top: Float = 1.80
    static let bottom: Float = -0.04
    /// What the camera frames: the figure and the track on the floor in front of it.
    static let frameBottom: Float = -0.30
    static let heart = SIMD3<Float>(0.035, 1.29, 0.05)
    static let core = SIMD3<Float>(0, 1.06, 0.02)
    static let trackRadius: Float = 0.58

    static let shapes: [Shape] = [
        // Head, neck and trunk.
        Shape(ellipsoid: Ellipsoid(center: [0, 1.665, 0.01], radii: [0.080, 0.110, 0.095]), segment: .torso, region: nil),
        Shape(ellipsoid: Ellipsoid(center: [0, 1.665, 0.095], radii: [0.016, 0.03, 0.02]), segment: .torso, region: nil),
        Shape(ellipsoid: Ellipsoid(center: [0, 1.515, -0.005], radii: [0.052, 0.07, 0.052]), segment: .torso, region: nil),
        Shape(ellipsoid: Ellipsoid(center: [0, 1.30, 0], radii: [0.17, 0.17, 0.11]), segment: .torso, region: .training),
        Shape(ellipsoid: Ellipsoid(center: [0, 1.08, 0.008], radii: [0.14, 0.14, 0.10]), segment: .torso, region: .energy),
        Shape(ellipsoid: Ellipsoid(center: [0, 0.93, 0], radii: [0.155, 0.10, 0.10]), segment: .torso, region: nil),
        // Shoulders, arms and hands.
        Shape(ellipsoid: Ellipsoid(center: [0.19, 1.40, 0], radii: [0.07, 0.06, 0.07]), segment: .torso, region: .training),
        Shape(ellipsoid: Ellipsoid(center: [-0.19, 1.40, 0], radii: [0.07, 0.06, 0.07]), segment: .torso, region: .training),
        Shape(ellipsoid: Ellipsoid(center: [0.215, 1.25, 0], radii: [0.045, 0.15, 0.05]), segment: .upperArmLeft, region: .training),
        Shape(ellipsoid: Ellipsoid(center: [-0.215, 1.25, 0], radii: [0.045, 0.15, 0.05]), segment: .upperArmRight, region: .training),
        Shape(ellipsoid: Ellipsoid(center: [0.23, 0.98, 0], radii: [0.037, 0.13, 0.04]), segment: .forearmLeft, region: .training),
        Shape(ellipsoid: Ellipsoid(center: [-0.23, 0.98, 0], radii: [0.037, 0.13, 0.04]), segment: .forearmRight, region: .training),
        Shape(ellipsoid: Ellipsoid(center: [0.235, 0.80, 0.01], radii: [0.028, 0.07, 0.042]), segment: .forearmLeft, region: nil),
        Shape(ellipsoid: Ellipsoid(center: [-0.235, 0.80, 0.01], radii: [0.028, 0.07, 0.042]), segment: .forearmRight, region: nil),
        // Legs and feet.
        Shape(ellipsoid: Ellipsoid(center: [0.09, 0.70, 0], radii: [0.075, 0.23, 0.08]), segment: .thighLeft, region: .steps),
        Shape(ellipsoid: Ellipsoid(center: [-0.09, 0.70, 0], radii: [0.075, 0.23, 0.08]), segment: .thighRight, region: .steps),
        Shape(ellipsoid: Ellipsoid(center: [0.09, 0.29, -0.01], radii: [0.055, 0.215, 0.06]), segment: .calfLeft, region: .steps),
        Shape(ellipsoid: Ellipsoid(center: [-0.09, 0.29, -0.01], radii: [0.055, 0.215, 0.06]), segment: .calfRight, region: .steps),
        Shape(ellipsoid: Ellipsoid(center: [0.09, 0.03, 0.045], radii: [0.045, 0.032, 0.12]), segment: .calfLeft, region: .steps),
        Shape(ellipsoid: Ellipsoid(center: [-0.09, 0.03, 0.045], radii: [0.045, 0.032, 0.12]), segment: .calfRight, region: .steps),
        // Knees and elbows, so the joints stay closed as the limbs bend.
        Shape(ellipsoid: Ellipsoid(center: [0.09, 0.50, 0], radii: [0.058, 0.06, 0.06]), segment: .calfLeft, region: .steps),
        Shape(ellipsoid: Ellipsoid(center: [-0.09, 0.50, 0], radii: [0.058, 0.06, 0.06]), segment: .calfRight, region: .steps),
        Shape(ellipsoid: Ellipsoid(center: [0.225, 1.11, 0], radii: [0.04, 0.045, 0.043]), segment: .forearmLeft, region: .training),
        Shape(ellipsoid: Ellipsoid(center: [-0.225, 1.11, 0], radii: [0.04, 0.045, 0.043]), segment: .forearmRight, region: .training),
    ]

    init() {
        var random = SplitMix(seed: 0x626F_6479)
        var points: [Point] = []
        points.reserveCapacity(8_000)
        // The skin: each shape's surface where it is not inside another, so the figure is one smooth outline.
        for (index, shape) in Self.shapes.enumerated() {
            let others = Self.shapes.enumerated().filter { $0.offset != index }.map(\.element.ellipsoid)
            for (position, normal) in shape.ellipsoid.surface(count: Int(shape.ellipsoid.area * 2_900)) {
                guard !others.contains(where: { $0.contains(position, margin: 0.99) }) else { continue }
                points.append(Point(position: position, normal: normal, segment: shape.segment, kind: .skin,
                                    region: shape.region, phase: 0))
            }
        }
        // The heart: a small cloud, a little left in the chest.
        for _ in 0..<150 {
            let unit = Self.inside(&random)
            points.append(Point(position: Self.heart + unit * SIMD3(0.04, 0.045, 0.035), normal: .zero, segment: .torso,
                                kind: .heart, region: .pulse, phase: 1 - simd_length(unit)))
        }
        // Energy: sparks rising through the middle of the body.
        for _ in 0..<170 {
            let unit = Self.inside(&random)
            points.append(Point(position: Self.core + unit * SIMD3(0.09, 0.03, 0.06), normal: .zero, segment: .torso,
                                kind: .ember, region: .energy, phase: random.next(0, 1)))
        }
        // The track on the floor, a lap for the day's distance.
        for step in 0..<180 {
            let t = Float(step) / 180
            let angle = t * 2 * .pi - .pi / 2
            points.append(Point(position: [cos(angle) * Self.trackRadius, 0, sin(angle) * Self.trackRadius],
                                normal: .zero, segment: .torso, kind: .track, region: .distance, phase: t))
        }
        self.points = points
    }

    private static func inside(_ random: inout SplitMix) -> SIMD3<Float> {
        var unit: SIMD3<Float>
        repeat {
            unit = [random.next(-1, 1), random.next(-1, 1), random.next(-1, 1)]
        } while simd_length_squared(unit) > 1
        return unit
    }

    /// Where every segment is at `phase` of a stride (0 to 1), as a turn and a shift: hips swing, knees bend as the leg
    /// comes forward, arms swing against the legs and the body rises a little on each step. `amount` 0 stands still.
    static func pose(_ phase: Float, amount: Float = 1) -> [Segment: (matrix: simd_float3x3, shift: SIMD3<Float>)] {
        let angle = phase * 2 * .pi
        let swing = sin(angle) * 0.24 * amount
        let arm = sin(angle) * 0.2 * amount
        let lift = abs(cos(angle)) * 0.012 * amount
        // Forward is +z; a turn about x by a negative angle brings a hanging limb forward.
        let local: [Segment: Float] = [
            .torso: 0,
            .thighLeft: -swing, .thighRight: swing,
            .calfLeft: max(0, cos(angle)) * 0.48 * amount, .calfRight: max(0, -cos(angle)) * 0.48 * amount,
            .upperArmLeft: arm, .upperArmRight: -arm,
            .forearmLeft: -0.28 * amount - max(0, -sin(angle)) * 0.12 * amount,
            .forearmRight: -0.28 * amount - max(0, sin(angle)) * 0.12 * amount,
        ]
        var result: [Segment: (matrix: simd_float3x3, shift: SIMD3<Float>)] = [:]
        for segment in Segment.allCases {
            let turn = rotationX(local[segment] ?? 0)
            let pivot = segment.joint.pivot
            // About its own joint: p → R(p − pivot) + pivot.
            var matrix = turn
            var shift = pivot - turn * pivot
            if let parent = segment.joint.parent, let carried = result[parent] {
                matrix = carried.matrix * turn
                shift = carried.matrix * shift + carried.shift
            } else {
                shift += [0, lift, 0]
            }
            result[segment] = (matrix, shift)
        }
        return result
    }

    static func rotationX(_ angle: Float) -> simd_float3x3 {
        let (s, c) = (sin(angle), cos(angle))
        return simd_float3x3(columns: ([1, 0, 0], [0, c, s], [0, -s, c]))
    }
}

/// Fysisk aktivitet's five goals as parts of the body.
enum BodyRegion: Int, CaseIterable, Identifiable, Hashable {
    case pulse, training, energy, steps, distance

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .pulse: "Pulsminuter"
        case .training: "Träning"
        case .energy: "Energi"
        case .steps: "Steg"
        case .distance: "Distans"
        }
    }

    /// The goal colours from Dagens mål.
    var rgb: SIMD3<Float> {
        switch self {
        case .pulse: [0.86, 0.25, 0.33]
        case .training: [0.62, 0.18, 0.40]
        case .energy: [0.84, 0.40, 0.16]
        case .steps: [0.16, 0.40, 0.80]
        case .distance: [0.12, 0.54, 0.40]
        }
    }

    /// Where the camera turns to show it.
    var yaw: Float {
        switch self {
        case .pulse: 0.35
        case .training: 0.9
        case .energy: 0.2
        case .steps: 1.2
        case .distance: 0.5
        }
    }
}
