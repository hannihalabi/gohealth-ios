import Foundation
import simd

/**
 The shapes behind GoHealth/HeartPoints.bin: a chest with ribs, spine and collarbones, and in it the heart, the great
 vessels and the lungs as solids with the proportions of an adult's. The heart is twelve to thirteen centimetres across, a little under half the width of the lungs, and lies
 between them with two thirds of it on the left and its tip down to the left and forward. Each solid is a distance
 function, made of a few rounded shapes melted together, and dots are spread evenly over its surface. Not part of the
 app: scripts/make-heart-points.sh runs it and Tests/HeartModelTests.swift checks that the file is up to date.
 */
enum HeartShape {
    static let skin: [Ellipsoid] = [
        Ellipsoid(center: [0, 1.535, -0.005], radii: [0.058, 0.10, 0.06]),
        Ellipsoid(center: [0, 1.42, -0.015], radii: [0.205, 0.075, 0.095]),
        Ellipsoid(center: [0.195, 1.39, 0], radii: [0.066, 0.076, 0.07]),
        Ellipsoid(center: [-0.195, 1.39, 0], radii: [0.066, 0.076, 0.07]),
        Ellipsoid(center: [0.216, 1.21, 0], radii: [0.05, 0.15, 0.055]),
        Ellipsoid(center: [-0.216, 1.21, 0], radii: [0.05, 0.15, 0.055]),
        Ellipsoid(center: [0, 1.25, 0], radii: [0.165, 0.19, 0.112]),
        Ellipsoid(center: [0, 1.05, 0.01], radii: [0.145, 0.13, 0.105]),
        // The lower ribs, round the base of the lungs.
        Ellipsoid(center: [0, 1.165, -0.006], radii: [0.168, 0.165, 0.118]),
        // The upper ribs, which fill out the chest under the collarbones.
        Ellipsoid(center: [0, 1.355, -0.01], radii: [0.172, 0.095, 0.108]),
    ]
    static var thorax: Ellipsoid { skin[6] }

    /// The heart's muscle: the left ventricle to the tip, the right in front of it and up to the pulmonary artery, the
    /// two atria and their ears.
    static let chambers: [Solid] = [
        .cone([0.029, 1.205, 0.010], [0.067, 1.158, 0.043], 0.0360, 0.0190),
        .cone([0.050, 1.196, 0.018], [0.060, 1.176, 0.030], 0.0285, 0.0262),
        .cone([-0.002, 1.191, 0.033], [0.048, 1.161, 0.049], 0.0290, 0.0175),
        .cone([0.006, 1.204, 0.042], [0.020, 1.240, 0.042], 0.0245, 0.0155),
        .ellipsoid([-0.020, 1.214, 0.013], [0.0255, 0.036, 0.029]),
        .ellipsoid([0.010, 1.230, -0.016], [0.036, 0.026, 0.022]),
        .cone([-0.022, 1.241, 0.026], [-0.004, 1.246, 0.047], 0.0125, 0.0080),
        .cone([0.046, 1.233, 0.004], [0.043, 1.242, 0.030], 0.0120, 0.0072),
    ]

    /// A vessel's centre line in the direction the blood flows, and its radius at the start and at the end.
    struct Vessel {
        let kind: HeartModel.Kind
        let radii: (Float, Float)
        let path: [SIMD3<Float>]

        init(_ kind: HeartModel.Kind, _ start: Float, _ end: Float, _ path: [SIMD3<Float>]) {
            self.kind = kind
            radii = (start, end)
            self.path = path
        }

        var length: Float { zip(path, path.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } }
    }

    /// The aorta up from the heart, over its arch and down behind it, with the first part of its three branches to the
    /// head and the arms; the superior vena cava from the head and arms and the inferior from below; the pulmonary
    /// artery from the right ventricle, in front of the aorta, and its branch to each lung.
    static let vessels: [Vessel] = [
        Vessel(.artery, 0.0142, 0.0108, [[0.004, 1.222, 0.024], [-0.006, 1.262, 0.031], [-0.006, 1.298, 0.026],
                                         [0.006, 1.326, 0.010], [0.022, 1.329, -0.014], [0.031, 1.308, -0.036],
                                         [0.029, 1.260, -0.048], [0.024, 1.190, -0.052], [0.018, 1.085, -0.050]]),
        Vessel(.artery, 0.0068, 0.0058, [[0.000, 1.326, 0.014], [-0.010, 1.356, 0.014], [-0.019, 1.384, 0.010],
                                         [-0.030, 1.416, 0.006]]),
        Vessel(.artery, 0.0050, 0.0044, [[0.010, 1.330, 0.002], [0.016, 1.366, 0.004], [0.021, 1.420, 0.008]]),
        Vessel(.artery, 0.0054, 0.0046, [[0.022, 1.332, -0.014], [0.031, 1.366, -0.010], [0.048, 1.410, -0.006]]),
        Vessel(.vein, 0.0080, 0.0108, [[-0.037, 1.412, 0.010], [-0.034, 1.362, 0.014], [-0.034, 1.310, 0.015],
                                       [-0.030, 1.238, 0.014]]),
        Vessel(.vein, 0.0105, 0.0118, [[-0.016, 1.085, -0.012], [-0.021, 1.140, -0.004], [-0.025, 1.185, 0.006]]),
        Vessel(.vein, 0.0100, 0.0066, [[0.030, 1.291, 0.004], [0.0, 1.287, -0.006], [-0.040, 1.281, -0.010],
                                       [-0.072, 1.266, -0.018]]),
        Vessel(.pulmonary, 0.0150, 0.0128, [[0.018, 1.232, 0.043], [0.025, 1.260, 0.041], [0.030, 1.283, 0.026],
                                            [0.032, 1.294, 0.006]]),
        Vessel(.pulmonary, 0.0100, 0.0066, [[0.028, 1.293, 0.008], [0.048, 1.298, -0.006], [0.074, 1.288, -0.018]]),
    ]

    /// Signed distance to the heart's muscle, its chambers melted together so shallow grooves are left between them.
    static func heart(_ p: SIMD3<Float>) -> Float {
        chambers.reduce(Float.infinity) { Solid.union($0, $1.distance(p), 0.013) }
    }

    /// One lung: widest low in the chest and narrowing to a top above the collarbone, hollowed below by the dome of the
    /// diaphragm, which the liver lifts on the right, and towards the middle by the heart and the great vessels. In
    /// front of the heart the lungs draw aside, more on the left, so it shows. `side` is -1 for the right lung.
    static func lung(_ p: SIMD3<Float>, side: Float) -> Float {
        let q = SIMD3<Float>(p.x * side, p.y, p.z)
        let chest = Solid.union(Solid.ellipsoid([0.073, 1.190, -0.010], [0.069, 0.170, 0.084]).distance(q),
                                Solid.ellipsoid([0.055, 1.345, -0.018], [0.043, 0.088, 0.058]).distance(q), 0.05)
        guard chest < 0.03 else { return chest }
        let dome = Solid.ellipsoid([0.070, side < 0 ? 1.062 : 1.050, 0.004], [0.090, 0.112, 0.104]).distance(q)
        let middle = Solid.cone([0.004, 1.20, 0], [0, 1.43, 0], 0.030, 0.015).distance([p.x, p.y, 0])
        let heart = heart([p.x, p.y, min(p.z, 0.034)]) - 0.004
        return Solid.cut(Solid.cut(chest, dome, 0.026), min(middle, heart), 0.014)
    }

    /// How far a point is from the fissures between the lobes: a slanting one in each lung and a level one in the right.
    static func fissure(_ p: SIMD3<Float>, side: Float) -> Float {
        let slanting = (p.y - 1.235 + p.z * 1.15 + abs(p.x) * 0.25) / 1.54
        guard side < 0, slanting > 0 else { return abs(slanting) }
        return min(slanting, abs(p.y - 1.262 - (p.z - 0.02) * 0.15))
    }

    // MARK: Building

    static func model() -> HeartModel {
        var random = SplitMix(seed: 0x6865_6172)
        var points: [HeartModel.Kind: [HeartModel.Point]] = [:]
        func add(_ kind: HeartModel.Kind, _ dot: Solid.Dot, shade: Float) {
            points[kind, default: []].append(HeartModel.Point(position: dot.position, normal: dot.normal,
                                                              shade: min(max(shade, 0), 1)))
        }

        // The skin, one smooth outline over neck, shoulders, chest and the top of the belly.
        for (index, shape) in skin.enumerated() {
            let others = skin.enumerated().filter { $0.offset != index }.map(\.element)
            for (position, normal) in shape.surface(count: Int(shape.area * 5_000)) {
                guard position.y > HeartModel.bottom, position.y < HeartModel.top,
                      !others.contains(where: { $0.contains(position, margin: 0.995) }) else { continue }
                add(.skin, Solid.Dot(position: position, normal: normal), shade: 1)
            }
        }

        // Ribs from the spine round to the front, sloping down, with the breastbone, the collarbones and the spine.
        func bone(_ position: SIMD3<Float>, _ shade: Float) {
            guard position.y > HeartModel.bottom else { return }
            add(.bone, Solid.Dot(position: position, normal: .zero), shade: shade)
        }
        for side: Float in [-1, 1] {
            for rib in 0..<10 {
                let y = 1.40 - Float(rib) * 0.031
                let span: Float = rib < 7 ? 0.86 : 0.86 - Float(rib - 6) * 0.1
                for step in 0..<60 {
                    let angle = Float(step) / 59 * .pi * span
                    let height = y - 0.055 * angle / .pi
                    let across = max(1 - pow((height - thorax.center.y) / thorax.radii.y, 2), 0).squareRoot() * 0.96
                    bone([side * thorax.radii.x * across * sin(angle), height, -thorax.radii.z * across * cos(angle)], 0.6)
                }
            }
            for step in 0..<34 {
                let t = Float(step) / 33
                bone([side * (0.02 + 0.15 * t), 1.405 + 0.02 * t, 0.09 - 0.075 * t], 0.8)
            }
        }
        for vertebra in 0..<22 {
            let y = HeartModel.top - 0.012 - Float(vertebra) * 0.03
            for _ in 0..<9 {
                bone(SIMD3(0, y, -0.088) + SIMD3(random.next(-0.014, 0.014), random.next(-0.008, 0.008), random.next(-0.01, 0.01)), 1)
            }
        }

        // The heart, darker down in the grooves between its chambers.
        for dot in Solid.dots(box: ([-0.054, 1.126, -0.050], [0.094, 1.272, 0.084]), spacing: HeartModel.heartSpacing, distance: heart) {
            add(.heart, dot, shade: heart(dot.position + dot.normal * 0.008) / 0.008)
        }

        // The vessels as tubes, from where they leave the heart, with a little shadow there.
        for vessel in vessels {
            let width = max(vessel.radii.0, vessel.radii.1), spacing: Float = 0.0040
            let steps = max(Int(vessel.length / (spacing * 0.6)), 2)
            let dots = tube(steps: steps, ring: max(Int(2 * .pi * width / (spacing * 0.8)), 6),
                            center: { BrainModel.curve(vessel.path, $0) },
                            radius: { vessel.radii.0 + (vessel.radii.1 - vessel.radii.0) * $0 })
            for dot in Solid.thin(dots, spacing: spacing) {
                let muscle = heart(dot.position)
                // The pulmonary artery grows out of the muscle; the others go on behind it.
                guard muscle > (vessel.kind == .pulmonary ? 0 : -0.006) else { continue }
                add(vessel.kind, dot, shade: 0.45 + muscle / 0.012)
            }
        }

        // The lungs, darker along the fissures between their lobes.
        for side: Float in [-1, 1] {
            let box = (low: SIMD3<Float>(side < 0 ? -0.146 : 0, 1.075, -0.098), high: SIMD3<Float>(side < 0 ? 0 : 0.146, 1.438, 0.078))
            for dot in Solid.dots(box: box, spacing: HeartModel.lungSpacing, distance: { lung($0, side: side) }) {
                let open = lung(dot.position + dot.normal * 0.012, side: side) / 0.012
                let lobes = 1 - 0.55 * exp(-pow(fissure(dot.position, side: side) / 0.0032, 2))
                add(.lung, dot, shade: open * lobes)
            }
        }

        // The airways: the windpipe and the two main bronchi as tubes ringed with cartilage, and in each lung a tree that
        // divides six times, each branch towards the middle of the part of the lung it serves.
        let fork = SIMD3<Float>(0.002, 1.318, -0.012)
        var tubes: [(SIMD3<Float>, SIMD3<Float>, Float)] = [([0, 1.455, 0.008], fork, 0.0086)]
        for side: Float in [-1, 1] {
            let hilum = SIMD3<Float>(side < 0 ? -0.036 : 0.046, side < 0 ? 1.284 : 1.278, -0.018)
            tubes.append((fork, hilum, 0.0062))
            var volume: [SIMD3<Float>] = []
            while volume.count < 900 {
                let p = SIMD3<Float>(side * random.next(0.01, 0.142), random.next(1.10, 1.43), random.next(-0.09, 0.07))
                if lung(p, side: side) < -0.007 { volume.append(p) }
            }
            for (start, stop, depth) in branches(from: hilum, filling: volume) {
                let steps = max(Int(simd_distance(start, stop) / 0.0026), 1)
                for step in 0..<steps {
                    let position = simd_mix(start, stop, SIMD3(repeating: Float(step) / Float(steps)))
                    add(.airway, Solid.Dot(position: position, normal: .zero), shade: 1 - Float(depth) / 7)
                }
            }
        }
        for (start, stop, radius) in tubes {
            let length = simd_distance(start, stop)
            let dots = tube(steps: Int(length / 0.0014), ring: 28, center: { simd_mix(start, stop, SIMD3(repeating: $0)) },
                            radius: { _ in radius })
            for dot in Solid.thin(dots, spacing: 0.0042) {
                let along = simd_dot(dot.position - start, simd_normalize(stop - start))
                add(.windpipe, dot, shade: 0.72 + 0.28 * sin(along / 0.0062 * 2 * .pi))
            }
        }
        return HeartModel(points: points)
    }

    /// Dots around a tube, every other ring turned half a step.
    private static func tube(steps: Int, ring: Int, center: (Float) -> SIMD3<Float>,
                             radius: (Float) -> Float) -> [Solid.Dot] {
        (0...steps).flatMap { step -> [Solid.Dot] in
            let t = Float(step) / Float(steps)
            let ahead = center(min(t + 0.01, 1)) - center(max(t - 0.01, 0))
            let forward = simd_length(ahead) > 0 ? simd_normalize(ahead) : [0, 1, 0]
            let side = simd_normalize(simd_cross(forward, abs(forward.z) < 0.9 ? [0, 0, 1] : [1, 0, 0]))
            let up = simd_cross(forward, side)
            return (0..<ring).map { k in
                let angle = (Float(k) + (step % 2 == 0 ? 0 : 0.5)) / Float(ring) * 2 * .pi
                let normal = side * cos(angle) + up * sin(angle)
                return Solid.Dot(position: center(t) + normal * radius(t), normal: normal)
            }
        }
    }

    /// A tree that fills a volume, given as points spread through it: each branch heads for the middle of its points and
    /// then divides them in two across their longest side.
    private static func branches(from start: SIMD3<Float>, filling volume: [SIMD3<Float>],
                                 depth: Int = 1) -> [(SIMD3<Float>, SIMD3<Float>, Int)] {
        guard volume.count > 5, depth < 8 else { return [] }
        let middle = volume.reduce(.zero, +) / Float(volume.count)
        let stop = start + (middle - start) * (depth == 1 ? 0.3 : 0.5)
        let low = volume.reduce(volume[0]) { simd_min($0, $1) }, high = volume.reduce(volume[0]) { simd_max($0, $1) }
        let side = high - low
        let axis = side.y >= max(side.x, side.z) ? 1 : side.x >= side.z ? 0 : 2
        let halves = [volume.filter { $0[axis] < middle[axis] }, volume.filter { $0[axis] >= middle[axis] }]
        return [(start, stop, depth)] + halves.flatMap { branches(from: stop, filling: $0, depth: depth + 1) }
    }
}

/// A rounded shape as the distance to its surface, less than zero inside, and the ways to join two.
enum Solid {
    /// A cone with round ends: two balls with the skin stretched between them.
    case cone(SIMD3<Float>, SIMD3<Float>, Float, Float)
    case ellipsoid(SIMD3<Float>, SIMD3<Float>)

    struct Dot {
        var position: SIMD3<Float>
        /// Out of the surface.
        var normal: SIMD3<Float>
    }

    func distance(_ p: SIMD3<Float>) -> Float {
        switch self {
        case .cone(let a, let b, let r1, let r2):
            let axis = b - a, length = simd_length_squared(axis), dr = r1 - r2
            let along = length - dr * dr
            let pa = p - a, y = simd_dot(pa, axis), z = y - length
            let x2 = simd_length_squared(pa * length - axis * y)
            let y2 = y * y * length, z2 = z * z * length
            let k = (dr < 0 ? -1 : 1) * dr * dr * x2
            if (z < 0 ? -1 : 1) * along * z2 > k { return (x2 + z2).squareRoot() / length - r2 }
            if (y < 0 ? -1 : 1) * along * y2 < k { return (x2 + y2).squareRoot() / length - r1 }
            return ((x2 * along / length).squareRoot() + y * dr) / length - r1
        case .ellipsoid(let center, let radii):
            let q = p - center
            let near = simd_length(q / radii), slope = simd_length(q / (radii * radii))
            return slope > 0 ? near * (near - 1) / slope : -radii.min()
        }
    }

    /// Both, melted together within `k` of where they meet.
    static func union(_ a: Float, _ b: Float, _ k: Float) -> Float {
        guard a.isFinite, b.isFinite else { return min(a, b) }
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k / 4
    }

    /// The first without the second, the edge between them rounded.
    static func cut(_ a: Float, _ b: Float, _ k: Float) -> Float { -union(-a, b, k) }

    static func slope(_ p: SIMD3<Float>, _ distance: (SIMD3<Float>) -> Float) -> SIMD3<Float> {
        let h: Float = 0.0006
        let corners: [SIMD3<Float>] = [[1, -1, -1], [-1, -1, 1], [-1, 1, -1], [1, 1, 1]]
        return corners.reduce(.zero) { $0 + $1 * distance(p + $1 * h) } / (4 * h)
    }

    /// Dots over the whole surface, none closer to another than `spacing`: points spread through the box, and those near
    /// the surface moved onto it.
    static func dots(box: (low: SIMD3<Float>, high: SIMD3<Float>), spacing: Float,
                     distance: (SIMD3<Float>) -> Float) -> [Dot] {
        let size = box.high - box.low
        // Points that fill a box evenly (the R3 sequence), many enough that no gap is left.
        let step = SIMD3<Float>(0.8191725, 0.6710436, 0.5497005)
        let count = Int(size.x * size.y * size.z / (spacing * spacing * spacing) * 8)
        var dots: [Dot] = []
        var place = SIMD3<Float>(repeating: 0.5)
        for _ in 0..<count {
            place += step
            place -= place.rounded(.down)
            var p = box.low + place * size
            var d = distance(p)
            guard abs(d) < spacing * 1.6 else { continue }
            for _ in 0..<8 where abs(d) > spacing * 0.02 {
                let normal = slope(p, distance)
                p -= normal * d / max(simd_length_squared(normal), 0.2)
                d = distance(p)
            }
            guard abs(d) < spacing * 0.1 else { continue }
            dots.append(Dot(position: p, normal: simd_normalize(slope(p, distance))))
        }
        return thin(dots, spacing: spacing)
    }

    /// The dots without those closer than `spacing` to one before them.
    static func thin(_ dots: [Dot], spacing: Float) -> [Dot] {
        var kept: [Dot] = []
        var cells: [SIMD3<Int32>: [Int]] = [:]
        for dot in dots {
            let q = (dot.position / spacing).rounded(.down)
            let cell = SIMD3<Int32>(Int32(q.x), Int32(q.y), Int32(q.z))
            var crowded = false
            search: for x in Int32(-1)...1 {
                for y in Int32(-1)...1 {
                    for z in Int32(-1)...1 {
                        for index in cells[cell &+ SIMD3(x, y, z)] ?? []
                        where simd_distance_squared(kept[index].position, dot.position) < spacing * spacing {
                            crowded = true
                            break search
                        }
                    }
                }
            }
            if crowded { continue }
            cells[cell, default: []].append(kept.count)
            kept.append(dot)
        }
        return kept
    }
}
