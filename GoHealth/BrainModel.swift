import Foundation
import simd

/**
 Grounding's head and brain as points, for the hologram on its page: a grey bust like the avatar on Hem, see-through, with
 the brain inside and the five parts that grounding works on. Built once. Foundation and simd only, so the tests can check
 the geometry with swiftc. Units are about a decimetre: x to the right, y up, z out of the face.
 */
struct BrainModel {
    enum Part: UInt8 {
        /// The skin of the bust.
        case head
        /// The folded surface of the cerebrum.
        case cortex
        case cerebellum
        /// Brainstem and spinal cord.
        case stem
        /// The vagus nerves down the neck.
        case nerve
        /// Small parts deep inside: the amygdalae and the insulae.
        case core
    }

    struct Point {
        var position: SIMD3<Float>
        /// Out of the surface; zero inside a volume.
        var normal: SIMD3<Float>
        /// 0 in a fold, 1 on a ridge.
        var shade: Float
        var part: Part
        /// The region the point belongs to, or nil.
        var region: BrainRegion?
    }

    let points: [Point]
    /// Where each region's label points: one per side for the paired parts.
    let anchors: [BrainRegion: [SIMD3<Float>]]

    static let shared = BrainModel()

    /// The bust from the top of the head to the shoulders' fade.
    static let top: Float = 1.22
    static let bottom: Float = -1.92

    // The bust: cranium, face, chin, nose, brow, ears, neck and shoulders.
    static let head: [Ellipsoid] = [
        // Cranium, a little longer than wide.
        Ellipsoid(center: [0, 0.30, -0.08], radii: [0.80, 0.90, 0.98]),
        // Cheeks and jaw, nearly as wide as the skull at the cheekbones and narrowing to the chin.
        Ellipsoid(center: [0, -0.28, 0.16], radii: [0.68, 0.70, 0.72]),
        Ellipsoid(center: [0, -0.74, 0.40], radii: [0.36, 0.26, 0.38]),
        // Brow, nose and lips, so the profile reads as a face.
        Ellipsoid(center: [0, 0.22, 0.62], radii: [0.58, 0.16, 0.32]),
        Ellipsoid(center: [0, -0.14, 0.86], radii: [0.12, 0.28, 0.22]),
        Ellipsoid(center: [0, -0.52, 0.80], radii: [0.24, 0.11, 0.12]),
        Ellipsoid(center: [0.78, -0.08, -0.08], radii: [0.09, 0.24, 0.15]),
        Ellipsoid(center: [-0.78, -0.08, -0.08], radii: [0.09, 0.24, 0.15]),
        // Neck and the slope of the shoulders.
        Ellipsoid(center: [0, -1.22, -0.12], radii: [0.52, 0.66, 0.48]),
        Ellipsoid(center: [0, -1.98, -0.12], radii: [1.40, 0.46, 0.62]),
    ]

    // The cerebrum: two hemispheres with a temporal lobe each, the underside flatter.
    static let hemispheres: [Ellipsoid] = [
        Ellipsoid(center: [0.30, 0.37, -0.04], radii: [0.38, 0.48, 0.71]),
        Ellipsoid(center: [-0.30, 0.37, -0.04], radii: [0.38, 0.48, 0.71]),
        Ellipsoid(center: [0.47, 0.04, 0.08], radii: [0.20, 0.19, 0.40]),
        Ellipsoid(center: [-0.47, 0.04, 0.08], radii: [0.20, 0.19, 0.40]),
    ]
    static let cerebellum = Ellipsoid(center: [0, -0.04, -0.48], radii: [0.42, 0.21, 0.26])
    static let amygdalae = [Ellipsoid(center: [0.31, -0.02, 0.20], radii: [0.07, 0.07, 0.10]),
                            Ellipsoid(center: [-0.31, -0.02, 0.20], radii: [0.07, 0.07, 0.10])]
    static let insulae = [Ellipsoid(center: [0.50, 0.20, 0.12], radii: [0.07, 0.14, 0.22]),
                          Ellipsoid(center: [-0.50, 0.20, 0.12], radii: [0.07, 0.14, 0.22])]

    init() {
        var random = SplitMix(seed: 0x6E65_7276)
        var points: [Point] = []
        points.reserveCapacity(9_000)

        // The bust's skin: each ellipsoid's surface where it is not inside another, fading out over the shoulders.
        for (index, shape) in Self.head.enumerated() {
            let others = Self.head.enumerated().filter { $0.offset != index }.map(\.element)
            for (position, normal) in shape.surface(count: Int(shape.area * 190)) {
                guard position.y > Self.bottom, !others.contains(where: { $0.contains(position, margin: 0.995) }) else { continue }
                points.append(Point(position: position, normal: normal, shade: 1, part: .head, region: nil))
            }
        }

        // The cortex: folds as ridges and grooves, pushed out and in along the surface.
        for (index, shape) in Self.hemispheres.enumerated() {
            let others = Self.hemispheres.enumerated().filter { $0.offset != index && ($0.offset % 2) == (index % 2) }
                .map(\.element)
            for (point, normal) in shape.surface(count: Int(shape.area * 640)) {
                var position = point
                // The brain's underside is flatter than its top, and each hemisphere flat where it meets the other.
                if position.y < shape.center.y { position.y = shape.center.y + (position.y - shape.center.y) * 0.78 }
                if index < 2, (position.x - shape.center.x) * shape.center.x < 0 {
                    position.x = shape.center.x + (position.x - shape.center.x) * 0.74
                }
                guard !others.contains(where: { $0.contains(position, margin: 0.98) }) else { continue }
                let fold = Self.fold(position)
                position += normal * fold * 0.04
                points.append(Point(position: position, normal: normal, shade: 0.5 + 0.5 * fold,
                                    part: .cortex, region: Self.cortexRegion(position)))
            }
        }

        // The cerebellum, finely striped.
        for (position, normal) in Self.cerebellum.surface(count: 760) {
            guard !Self.hemispheres.contains(where: { $0.contains(position, margin: 0.97) }) else { continue }
            let stripe = 0.5 + 0.5 * sin(position.y * 70)
            points.append(Point(position: position + normal * stripe * 0.012, normal: normal, shade: stripe,
                                part: .cerebellum, region: nil))
        }

        // Brainstem down into the spinal cord; its lower part, the medulla, is where the vagus nerve begins.
        for step in 0..<260 {
            let t = Float(step) / 259
            let center = SIMD3<Float>(0, 0.12 - t * 1.75, -0.12 - t * 0.10)
            let radius: Float = t < 0.45 ? 0.095 : 0.06
            let angle = Float(step) * 2.399
            let normal = SIMD3<Float>(cos(angle), 0, sin(angle))
            let region: BrainRegion? = (0.25...0.5).contains(t) ? .vagus : nil
            points.append(Point(position: center + normal * radius, normal: normal, shade: 0.8, part: .stem, region: region))
        }

        // The vagus nerves: from the medulla down each side of the neck towards the chest.
        for side: Float in [-1, 1] {
            let path = [SIMD3<Float>(0.07 * side, -0.48, -0.16), SIMD3<Float>(0.15 * side, -1.05, -0.04),
                        SIMD3<Float>(0.20 * side, -1.55, 0.04), SIMD3<Float>(0.32 * side, -2.0, 0.14)]
            for step in 0..<150 {
                let t = Float(step) / 149
                let jitter = SIMD3<Float>(random.next(-0.012, 0.012), random.next(-0.012, 0.012), random.next(-0.012, 0.012))
                points.append(Point(position: Self.curve(path, t) + jitter, normal: .zero, shade: t,
                                    part: .nerve, region: .vagus))
            }
        }

        // The amygdalae and insulae as small clouds deep inside.
        for (shapes, region, count) in [(Self.amygdalae, BrainRegion.amygdala, 90), (Self.insulae, .insula, 130)] {
            for shape in shapes {
                for _ in 0..<count {
                    var unit: SIMD3<Float>
                    repeat {
                        unit = [random.next(-1, 1), random.next(-1, 1), random.next(-1, 1)]
                    } while simd_length_squared(unit) > 1
                    points.append(Point(position: shape.center + unit * shape.radii, normal: .zero,
                                        shade: 1 - simd_length(unit) * 0.5, part: .core, region: region))
                }
            }
        }

        self.points = points
        anchors = [
            .amygdala: Self.amygdalae.map(\.center),
            .prefrontal: [[0.30, 0.48, 0.66], [-0.30, 0.48, 0.66]],
            .vagus: [[0.13, -0.95, -0.06], [-0.13, -0.95, -0.06]],
            .insula: Self.insulae.map(\.center),
        ]
    }

    /// Ridges and grooves over the cortex, -1 to 1: crossing waves that bend, as the gyri do.
    static func fold(_ p: SIMD3<Float>) -> Float {
        let a = sin(p.x * 13 + sin(p.z * 9) * 1.6 + p.y * 4)
        let b = sin(p.z * 15 + sin(p.y * 11) * 1.4 - p.x * 3)
        let c = sin(p.y * 17 + sin(p.x * 7) * 1.8 + p.z * 5)
        return max(-1, min(1, (a * b + c * 0.55) * 0.9))
    }

    /// Which region a point on the cortex belongs to: the front, for the prefrontal cortex.
    static func cortexRegion(_ p: SIMD3<Float>) -> BrainRegion? {
        p.z > 0.34 && p.y > 0.0 ? .prefrontal : nil
    }

    /// A point along a Catmull-Rom curve through the points, t from 0 to 1.
    static func curve(_ points: [SIMD3<Float>], _ t: Float) -> SIMD3<Float> {
        let segments = Float(points.count - 1)
        let index = min(Int(t * segments), points.count - 2)
        let local = t * segments - Float(index)
        let p0 = points[max(index - 1, 0)], p1 = points[index], p2 = points[index + 1]
        let p3 = points[min(index + 2, points.count - 1)]
        let t2 = local * local, t3 = t2 * local
        // A step at a time: older compilers give up on the whole formula at once.
        var c: SIMD3<Float> = 2 * p0
        c -= 5 * p1
        c += 4 * p2
        c -= p3
        var d: SIMD3<Float> = 3 * p1
        d -= p0
        d -= 3 * p2
        d += p3
        var sum: SIMD3<Float> = 2 * p1
        sum += (p2 - p0) * local
        sum += c * t2
        sum += d * t3
        return 0.5 * sum
    }
}

struct Ellipsoid {
    let center: SIMD3<Float>
    let radii: SIMD3<Float>

    func contains(_ point: SIMD3<Float>, margin: Float = 1) -> Bool {
        let q = (point - center) / radii
        return simd_length_squared(q) < margin
    }

    /// The surface area, near enough (Knud Thomsen's formula).
    var area: Float {
        let p: Float = 1.6075
        let (a, b, c) = (pow(radii.x, p), pow(radii.y, p), pow(radii.z, p))
        return 4 * .pi * pow((a * b + a * c + b * c) / 3, 1 / p)
    }

    /// `count` points spread evenly over the surface, with the outward normal at each.
    func surface(count: Int) -> [(SIMD3<Float>, SIMD3<Float>)] {
        let golden = Float.pi * (3 - Float(5).squareRoot())
        return (0..<max(count, 1)).map { index in
            let y = 1 - 2 * (Float(index) + 0.5) / Float(count)
            let ring = (1 - y * y).squareRoot()
            let angle = golden * Float(index)
            let unit = SIMD3<Float>(cos(angle) * ring, y, sin(angle) * ring)
            return (center + unit * radii, simd_normalize(unit / radii))
        }
    }
}

/// How much of the bust the hologram shows at rest: all of it, or the head down to the neck, which takes less room.
enum BrainCrop {
    case bust, head

    /// The lowest point in the picture.
    var bottom: Float { self == .bust ? BrainModel.bottom : -1.36 }
    var height: Float { BrainModel.top - bottom }
    /// In the middle, turned so both the face and the side show.
    var resting: HologramPose { HologramPose(yaw: 0.45, center: [0, (BrainModel.top + bottom) / 2, 0], zoom: 1) }
}

/// The four parts of the brain and nervous system that Grounding works on, in the order they light up as today's
/// chapter is heard: a quarter of it each.
enum BrainRegion: Int, CaseIterable, Identifiable, Hashable {
    case amygdala, prefrontal, vagus, insula

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .amygdala: "Amygdala"
        case .prefrontal: "Prefrontala barken"
        case .vagus: "Vagusnerven"
        case .insula: "Insula"
        }
    }

    /// One or two words for the label in the hologram.
    var short: String {
        switch self {
        case .amygdala: "Amygdala"
        case .prefrontal: "Prefrontal"
        case .vagus: "Vagus"
        case .insula: "Insula"
        }
    }

    /// What it does, in a few words.
    var role: String {
        switch self {
        case .amygdala: "Larmcentralen"
        case .prefrontal: "Styrning och omdöme"
        case .vagus: "Parasympatiska nervsystemet"
        case .insula: "Interoception"
        }
    }

    /// What grounding does for it, briefly.
    var text: String {
        switch self {
        case .amygdala:
            "Hjärnans larm. Vid stress kan den ta över. När du riktar uppmärksamheten mot det du ser, hör och känner just nu kan larmet dämpas."
        case .prefrontal:
            "Planering, omdöme och impulskontroll. När larmet lägger sig får den tillbaka styrningen."
        case .vagus:
            "Huvudnerven i det parasympatiska nervsystemet, kroppens broms. Lugn andning och närvaro sänker pulsen och kan höja HRV."
        case .insula:
            "Interoception: att känna kroppen inifrån, som andningen, hjärtslagen och magen."
        }
    }

    /// Why listening, and gratitude above all, matters for it.
    var listening: String {
        switch self {
        case .amygdala:
            "Tacksamhet flyttar uppmärksamheten från hot till det som är tryggt och bra. Det ger larmet färre skäl att dra igång."
        case .prefrontal:
            "Att lyssna aktivt, utan att göra något annat, tränar fokus. Du väljer vad du tänker på i stället för att följa varje impuls."
        case .vagus:
            "Ett lugnt tempo och tacksamhet hör ihop med kroppens vila. Det kan märkas som lägre puls och högre HRV över tid."
        case .insula:
            "När du lyssnar i stillhet märker du lättare hur kroppen känns: andningen, spänningar och hjärtslagen."
        }
    }

    var symbol: String {
        switch self {
        case .amygdala: "bell.badge"
        case .prefrontal: "brain.head.profile"
        case .vagus: "wind"
        case .insula: "heart.text.square"
        }
    }

    /// Red, green and blue, from the organ colours on Hem.
    var rgb: SIMD3<Float> {
        switch self {
        case .amygdala: [0.73, 0.20, 0.47]
        case .prefrontal: [0.24, 0.39, 0.78]
        case .vagus: [0.06, 0.55, 0.52]
        case .insula: [0.52, 0.30, 0.76]
        }
    }

    /// How the hologram is seen while the region is chosen: the region in the middle and closer, turned to show it.
    var pose: HologramPose {
        switch self {
        case .amygdala: HologramPose(yaw: 0.95, center: [0, 0.06, 0.12], zoom: 1.6)
        case .prefrontal: HologramPose(yaw: 0.45, center: [0, 0.34, 0.28], zoom: 1.6)
        case .vagus: HologramPose(yaw: 0.6, center: [0, -0.85, -0.04], zoom: 1.45)
        case .insula: HologramPose(yaw: 1.35, center: [0, 0.2, 0.1], zoom: 1.6)
        }
    }

    /// Whether the region is lit, 0 or 1, when `progress` of today's chapter is heard: each lights at once when its
    /// quarter is done, in order, and none charges up bit by bit.
    func activation(_ progress: Double) -> Double {
        progress * Double(Self.allCases.count) >= Double(rawValue + 1) ? 1 : 0
    }
}

/// A small, fast and repeatable random source, so the model looks the same every time.
struct SplitMix {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func next(_ low: Float, _ high: Float) -> Float {
        low + (high - low) * Float(next() >> 40) / Float(1 << 24)
    }
}
