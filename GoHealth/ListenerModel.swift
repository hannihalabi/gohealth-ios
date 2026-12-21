import Foundation
import simd

/**
 The headphones and the eyes for Grounding's full-screen steps, on the same head as in `BrainModel` and in its units:
 about a decimetre, x to the right, y up, z out of the face. Large headphones that close around the ears: a padded band,
 arms that narrow towards the cups, and round shells with a plate on the outside. Foundation and simd only, so the tests
 can check with swiftc that they sit on the head.
 */
struct ListenerModel {
    struct Point {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        /// 1 along an edge or a seam, which is drawn stronger so the shape reads.
        var edge: Float
        /// Part of a cup rather than the band.
        var cup: Bool
    }

    let headphones: [Point]
    /// The eyes' height and how far out they sit, and where the face is there.
    static let eye = SIMD2<Float>(0.29, 0.03)

    static let shared = ListenerModel()

    /// The cups' middle, over the ears, from the head outwards.
    static let ear = SIMD3<Float>(0.80, -0.08, -0.08)
    /// The cups' half height and half depth.
    static let cup = SIMD2<Float>(0.43, 0.37)
    /// The top of the band.
    static let top: Float = 1.38

    init() {
        var points: [Point] = []
        Self.band(&points)
        for side: Float in [-1, 1] { Self.cup(side, &points) }
        headphones = points
    }

    // MARK: Headphones

    /// The middle line of the band, `t` from 0 at the left cup over the head to 1 at the right.
    static func line(_ t: Float) -> SIMD3<Float> {
        let base: Float = 0.40, reach: Float = 0.99
        let straight: Float = 0.03
        // The arms end at the top of the cups.
        if t < straight { return [-reach, base - 0.09 * (1 - t / straight), -0.08] }
        if t > 1 - straight { return line(1 - t) * [-1, 1, 1] }
        let angle = (t - straight) / (1 - 2 * straight) * .pi
        // A little squarer than a circle, as a band pulled apart is.
        let x = cos(angle), y = sin(angle), power: Float = 0.90
        return [-reach * copysign(pow(abs(x), power), x), base + (top - 0.06 - base) * pow(y, power), -0.08 + 0.03 * y]
    }

    private static func band(_ points: inout [Point]) {
        let steps = 104, around = 22
        for step in 0..<steps {
            let t = (Float(step) + 0.5) / Float(steps)
            let center = line(t)
            let along = simd_normalize(line(min(t + 0.004, 1)) - line(max(t - 0.004, 0)))
            let forward = SIMD3<Float>(0, 0, 1)
            let out = simd_normalize(simd_cross(along, forward)) * -1
            // Wide and padded on top, narrow at the cups.
            let height = pow(sin(t * .pi), 0.8)
            let width = 0.085 + 0.125 * height, thickness = 0.030 + 0.030 * height
            for index in 0..<around {
                let angle = (Float(index) + Float(step % 2) * 0.5) / Float(around) * 2 * .pi
                let c = cos(angle), s = sin(angle)
                // A rounded rectangle.
                let u = copysign(pow(abs(c), 0.55), c), v = copysign(pow(abs(s), 0.55), s)
                let normal = simd_normalize(forward * copysign(pow(abs(c), 1.45), c) / width
                                            + out * copysign(pow(abs(s), 1.45), s) / thickness)
                points.append(Point(position: center + forward * u * width + out * v * thickness, normal: normal,
                                    edge: 0, cup: false))
            }
            // Its two long edges.
            for z: Float in [-1, 1] {
                points.append(Point(position: center + forward * z * width * 0.94 + out * thickness * 0.94,
                                    normal: simd_normalize(out + forward * z), edge: 1, cup: false))
            }
        }
    }

    private static func cup(_ side: Float, _ points: inout [Point]) {
        // The shells lean in a little at the bottom, as on a head.
        let lean: Float = 0.06
        func place(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
            [side * (ear.x + x + y * lean), ear.y + y, ear.z + z]
        }
        func ring(_ x: Float, _ scale: Float, _ count: Int, turn: Float, edge: Float, normal: (Float, Float) -> SIMD3<Float>) {
            for index in 0..<count {
                let angle = (Float(index) + turn) / Float(count) * 2 * .pi
                let c = cos(angle), s = sin(angle)
                points.append(Point(position: place(x, s * cup.x * scale, c * cup.y * scale),
                                    normal: simd_normalize(normal(s, c) * [side, 1, 1]), edge: edge, cup: true))
            }
        }
        // The cushion: a thick oval ring against the head.
        let tube: Float = 0.095
        for row in 0..<9 {
            let angle = (Float(row) + 0.5) / 9 * 2 * .pi
            let x = 0.02 + tube * 0.9 * cos(angle), scale = 0.80 + tube / 0.40 * sin(angle)
            ring(x, scale, Int(66 * scale), turn: Float(row % 2) * 0.5, edge: 0) { s, c in
                [cos(angle), s * sin(angle), c * sin(angle)]
            }
        }
        // The shell: its side, a rounded corner and the plate on the outside.
        for row in 0..<4 {
            ring(0.12 + Float(row) * 0.035, 1.0, 74, turn: Float(row % 2) * 0.5, edge: 0) { s, c in [0, s, c] }
        }
        for row in 0..<3 {
            let angle = (Float(row) + 0.7) / 3.4 * .pi / 2
            ring(0.225 + 0.075 * sin(angle), 0.86 + 0.14 * cos(angle), 72, turn: Float(row % 2) * 0.5, edge: 0) { s, c in
                [sin(angle), s * cos(angle), c * cos(angle)]
            }
        }
        var scale: Float = 0.70
        var row = 0
        while scale > 0.04 {
            ring(0.312, scale, max(Int(64 * scale), 5), turn: Float(row % 2) * 0.5, edge: 0) { _, _ in [1, 0, 0] }
            scale -= 0.088
            row += 1
        }
        // The seams: where the shell meets the cushion, and around the plate.
        ring(0.105, 1.01, 120, turn: 0, edge: 1) { s, c in [-0.4, s, c] }
        ring(0.302, 0.84, 110, turn: 0, edge: 1) { s, c in [0.9, s * 0.4, c * 0.4] }
        ring(0.314, 0.77, 100, turn: 0, edge: 0.7) { _, _ in [1, 0, 0] }
    }

    // MARK: Eyes

    /// How far out of the face the skin is at a point seen from the front, for the eyes to lie on.
    static func face(_ x: Float, _ y: Float) -> Float {
        BrainModel.head.compactMap { shape -> Float? in
            let dx = (x - shape.center.x) / shape.radii.x, dy = (y - shape.center.y) / shape.radii.y
            let left = 1 - dx * dx - dy * dy
            return left > 0 ? shape.center.z + shape.radii.z * left.squareRoot() : nil
        }.max() ?? 0
    }

    /// The two eyes, `closed` from 0, wide open, to 1, shut with the lashes down. Each dot has a strength; the iris goes
    /// as the lid passes over it.
    static func eyes(closed: Float) -> [(position: SIMD3<Float>, strength: Float, iris: Bool)] {
        var dots: [(position: SIMD3<Float>, strength: Float, iris: Bool)] = []
        let half: Float = 0.165
        func lid(_ u: Float) -> Float {
            let arch = 1 - u * u
            return (1 - closed) * 0.090 * pow(arch, 0.8) - closed * 0.052 * arch
        }
        for side: Float in [-1, 1] {
            func add(_ x: Float, _ y: Float, _ strength: Float, iris: Bool = false) {
                let px = side * (eye.x + x), py = eye.y + y
                dots.append(([px, py, face(px, py) + 0.012], strength, iris))
            }
            for index in 0..<30 {
                let u = Float(index) / 29 * 2 - 1
                add(u * half, lid(u), 1)
                add(u * half, -0.052 * (1 - u * u), 0.55)
            }
            for index in 1..<8 {
                let u = Float(index) / 8 * 2 - 1
                for step in 1...4 {
                    let out = Float(step) / 4 * 0.055
                    add(u * (half + out * 0.9), lid(u) + out * (0.9 - 1.9 * closed), (1 - Float(step) / 6) * (0.35 + 0.65 * closed))
                }
            }
            for (radius, count) in [(0.066, 26), (0.030, 11), (0.018, 7), (0.006, 2)] as [(Float, Int)] {
                for index in 0..<count {
                    let angle = Float(index) / Float(count) * 2 * .pi
                    let x = radius * cos(angle), y = 0.012 + radius * sin(angle)
                    guard y < lid(x / half) - 0.006, y > -0.052 * (1 - (x / half) * (x / half)) else { continue }
                    add(x, y, 1, iris: true)
                }
            }
        }
        return dots
    }
}

// MARK: - The steps

/// Grounding's way in full screen: three steps to get ready, then the sound.
enum ListenerStep: Int, CaseIterable {
    case headphones, eyes, room, listening
}

/// The head at one moment.
struct ListenerLook: Equatable {
    var pose: HologramPose
    /// The headphones: 0 above the head, 1 on.
    var worn: Double
    /// How clearly they show.
    var phones: Double
    /// The glow of headphones that are connected.
    var lit: Double
    var closed: Double
    /// How clearly the eyes show.
    var eyes: Double
    var nerve: Double
    /// The ring around the head.
    var ring: Double

    static func mix(_ a: ListenerLook, _ b: ListenerLook, _ t: Double) -> ListenerLook {
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        let k = Float(t)
        let pose = HologramPose(yaw: a.pose.yaw + (b.pose.yaw - a.pose.yaw) * k,
                                center: a.pose.center + (b.pose.center - a.pose.center) * k,
                                zoom: a.pose.zoom + (b.pose.zoom - a.pose.zoom) * k)
        return ListenerLook(pose: pose, worn: m(a.worn, b.worn), phones: m(a.phones, b.phones), lit: m(a.lit, b.lit),
                            closed: m(a.closed, b.closed), eyes: m(a.eyes, b.eyes), nerve: m(a.nerve, b.nerve), ring: m(a.ring, b.ring))
    }
}

/// The steps' movements by the clock.
enum ListenerMotion {
    /// The headphones wait above the head, glide down, rest there and fade, over and over until they are on.
    static let glide = 0.35...1.75
    private static let rest = 3.4, period = 4.0
    /// The eyes are open for a moment and then close.
    static let blink = 0.9...2.7

    static func smooth(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// When headphones found `connected` seconds into the step sit on the head: the glide under way is finished first.
    static func settled(_ connected: Double) -> Double {
        let into = connected.truncatingRemainder(dividingBy: period)
        let start = connected - into + (into < rest ? 0 : period)
        return max(connected, start + glide.upperBound)
    }

    /// The head `time` seconds into a step. `connected` is when the headphones were found, nil before.
    static func look(_ step: ListenerStep, _ time: Double, connected: Double?, still: Bool) -> ListenerLook {
        let middle = SIMD3<Float>(0, 0.02, 0)
        switch step {
        case .headphones:
            var worn = 1.0, phones = 1.0
            if !still, time < (connected.map(settled) ?? .infinity) {
                let into = time.truncatingRemainder(dividingBy: period)
                worn = smooth((into - glide.lowerBound) / (glide.upperBound - glide.lowerBound))
                phones = min(smooth(into / 0.35), 1 - smooth((into - rest) / (period - rest)))
            }
            let lit = connected.map { smooth((time - settled($0)) / 0.5) } ?? 0
            let turn = still ? 0 : sin(time * 0.7) * 0.16
            return ListenerLook(pose: HologramPose(yaw: Float(0.38 + turn), center: middle, zoom: 1.2), worn: worn, phones: phones,
                                lit: lit, closed: 0, eyes: 0.5, nerve: 0, ring: 0)
        case .eyes:
            let closed = still ? 1 : smooth((time - blink.lowerBound) / (blink.upperBound - blink.lowerBound))
            return ListenerLook(pose: HologramPose(yaw: 0.10, center: [0, 0.10, 0.2], zoom: 1.75), worn: 1, phones: 1, lit: 0.35,
                                closed: closed, eyes: 1, nerve: 0, ring: 0)
        case .room:
            return ListenerLook(pose: HologramPose(yaw: 0, center: middle, zoom: 1), worn: 1, phones: 1, lit: 0.35, closed: 1,
                                eyes: 0.8, nerve: 0, ring: 1)
        case .listening:
            return ListenerLook(pose: HologramPose(yaw: 0, center: middle, zoom: 1), worn: 1, phones: 1, lit: 0.6, closed: 1,
                                eyes: 0.8, nerve: 1, ring: 1)
        }
    }
}
