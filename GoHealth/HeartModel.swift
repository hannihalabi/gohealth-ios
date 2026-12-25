import Foundation
import simd

/**
 Fysisk aktivitet's heart and lungs as points, for the hologram on top of Aktivitet: a see-through chest with ribs, spine
 and collarbones, the heart with the great arteries and veins at its base, and the two lungs with their airways. The
 points lie evenly over the surfaces and are worked out
 beforehand from the shapes in scripts/HeartShape.swift, so the app only reads them; scripts/make-heart-points.sh writes
 the file again after a change there. Foundation and simd only, so the tests can check it with swiftc. Units are metres:
 x to the body's left (the viewer's right from the front), y up from the floor, z forward.
 */
struct HeartModel {
    enum Kind: UInt8 {
        case skin, bone
        case lung
        /// The fine airways inside the lungs, as lines.
        case airway
        /// The windpipe and its first two branches, as tubes.
        case windpipe
        case heart
        /// The aorta and the veins, behind the heart's front.
        case artery, vein
        /// The pulmonary artery, which leaves the heart in front of the aorta.
        case pulmonary
    }

    struct Point: Equatable {
        var position: SIMD3<Float>
        /// Out of the surface; zero along a line.
        var normal: SIMD3<Float>
        /// 1 on an open surface, less down in a groove; for the airways 1 at the windpipe and less for each branching.
        var shade: Float
    }

    let points: [Kind: [Point]]
    subscript(kind: Kind) -> [Point] { points[kind] ?? [] }

    static let shared = HeartModel(Bundle.main.url(forResource: "HeartPoints", withExtension: "bin")
        .flatMap { try? Data(contentsOf: $0) } ?? Data())

    static let top: Float = 1.56
    static let bottom: Float = 0.98
    /// How far apart the dots are on the heart, and on the lungs.
    static let heartSpacing: Float = 0.0030
    static let lungSpacing: Float = 0.0064
    /// The height the picture shows at a zoom of 1: from the neck to under the lungs.
    static let height: Float = 0.427
    static let heartCenter = SIMD3<Float>(0.020, 1.198, 0.026)
    /// Where the great vessels hold the heart: it squeezes towards this point.
    static let heartBase = SIMD3<Float>(0.014, 1.246, 0.034)
    /// Where the lungs hang: they swell out and down from here.
    static let lungRoot = SIMD3<Float>(0, 1.405, -0.01)
    /// From the base of the lungs to their tops.
    static let lungHeights: ClosedRange<Float> = 1.125...1.433
    /// The whole chest, turned a little so the heart's front shows.
    static let resting = HologramPose(yaw: -0.12, center: [0.002, 1.290, 0], zoom: 1)

    // MARK: The file

    /// The middle of the box the points lie in and half its size, for storing a position as three whole numbers.
    private static let box = (center: SIMD3<Float>(0, 1.27, 0), half: SIMD3<Float>(repeating: 0.32))
    /// Position, normal, shade and kind.
    private static let stride = 11

    init(points: [Kind: [Point]]) { self.points = points }

    init(_ data: Data) {
        var points: [Kind: [Point]] = [:]
        data.withUnsafeBytes { bytes in
            for start in Swift.stride(from: 0, through: bytes.count - Self.stride, by: Self.stride) {
                guard let kind = Kind(rawValue: bytes[start + 10]) else { continue }
                func place(_ k: Int) -> Float {
                    Float(Int16(bitPattern: UInt16(bytes[start + k * 2]) | UInt16(bytes[start + k * 2 + 1]) << 8)) / 32_767
                }
                func lean(_ k: Int) -> Float { Float(Int8(bitPattern: bytes[start + 6 + k])) / 127 }
                points[kind, default: []].append(Point(
                    position: Self.box.center + SIMD3(place(0), place(1), place(2)) * Self.box.half,
                    normal: SIMD3(lean(0), lean(1), lean(2)),
                    shade: Float(bytes[start + 9]) / 255))
            }
        }
        self.points = points
    }

    var data: Data {
        var data = Data()
        for (kind, points) in points.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            for point in points {
                let place = (point.position - Self.box.center) / Self.box.half
                for k in 0..<3 {
                    let bits = UInt16(bitPattern: Int16((min(max(place[k], -1), 1) * 32_767).rounded()))
                    data.append(contentsOf: [UInt8(bits & 255), UInt8(bits >> 8)])
                }
                for k in 0..<3 { data.append(UInt8(bitPattern: Int8((point.normal[k] * 127).rounded()))) }
                data.append(UInt8((min(max(point.shade, 0), 1) * 255).rounded()))
                data.append(kind.rawValue)
            }
        }
        return data
    }
}

/// The two organs the labels belong to, each with its own colour: a red heart and plum lungs.
enum CirculationOrgan: Hashable {
    case heart, lungs

    var rgb: SIMD3<Float> { self == .heart ? [0.86, 0.25, 0.33] : [0.62, 0.18, 0.40] }
}

/**
 What the circulation hologram shows, each as a label pointing at its part. The heart's on the right, from the ceiling
 to the floor: the highest pulse today, the pulse minutes, HRV and Dagspuls, the resting pulse awake. The lungs' on the left: the
 breathing rate, VO₂ max and the oxygen saturation.
 */
enum CirculationMeasure: Int, CaseIterable, Identifiable, Hashable {
    case maxPulse, pulseMinutes, hrv, restingPulse, breathing, vo2Max, oxygen

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .maxPulse: "Maxpuls"
        case .pulseMinutes: "HPₘ"
        case .hrv: "HRV"
        case .restingPulse: "Dagspuls"
        case .breathing: "AF i snitt"
        case .vo2Max: "VO₂ max"
        case .oxygen: "SpO₂"
        }
    }

    /// What VoiceOver says.
    var spoken: String {
        switch self {
        case .pulseMinutes: "Minuter med hög puls"
        case .restingPulse: "Vilopuls på dagen"
        default: title
        }
    }

    /// The organ it belongs to, for its colour.
    var organ: CirculationOrgan {
        switch self {
        case .maxPulse, .pulseMinutes, .hrv, .restingPulse: .heart
        case .breathing, .vo2Max, .oxygen: .lungs
        }
    }

    /// Where its label points, in the model: the arch of the aorta, which takes the blood of every beat, the heart's front, the sinus node that sets each beat,
    /// its tip; the windpipe; high and low in the lung on the label's side.
    var anchor: SIMD3<Float> {
        switch self {
        case .maxPulse: [0.032, 1.322, -0.016]
        case .pulseMinutes: [0.058, 1.224, 0.030]
        case .hrv: [-0.030, 1.243, 0.030]
        case .restingPulse: [0.073, 1.150, 0.055]
        case .breathing: [0, 1.400, 0.012]
        case .vo2Max: [-0.072, 1.300, 0.056]
        case .oxygen: [-0.088, 1.190, 0.062]
        }
    }

    /// How the hologram is seen while its label is chosen: the heart, or the lungs, in the middle and closer, turned so
    /// that the point the label names faces the viewer.
    var pose: HologramPose {
        let heart: SIMD3<Float> = [0.018, 1.212, 0.026]
        return switch self {
        case .maxPulse: HologramPose(yaw: -0.3, center: heart + [0, 0.014, 0], zoom: 1.42)
        case .pulseMinutes: HologramPose(yaw: -0.2, center: heart, zoom: 1.42)
        case .hrv: HologramPose(yaw: 0.45, center: heart, zoom: 1.42)
        case .restingPulse: HologramPose(yaw: -0.6, center: heart, zoom: 1.42)
        case .breathing: HologramPose(yaw: 0.1, center: [0, 1.290, 0], zoom: 1)
        case .vo2Max, .oxygen: HologramPose(yaw: 0.35, center: [0, 1.290, 0], zoom: 1)
        }
    }

    /// Where its label sits, as a share of the height down the hologram: the heart's on the right, the lungs' on the
    /// left.
    var height: Double {
        switch self {
        case .maxPulse: 0.32
        case .pulseMinutes: 0.50
        case .hrv: 0.68
        case .restingPulse: 0.86
        case .breathing: 0.10
        case .vo2Max: 0.46
        case .oxygen: 0.82
        }
    }
}
