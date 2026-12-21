import SwiftUI
import simd

/**
 Grounding in full screen: the head from Återhämtning, in light dots on the dark, shows what to do without words. The
 headphones come down over the ears, the eyes close, and the ring around the head is the sound in the room, pushed out by
 noise and calm inside its limit when it is quiet. While the sound plays the ring is how far it has come, and signals run
 down the vagus nerves.
 */
/// What the ring around the head shows.
enum ListenerRing: Equatable {
    /// The loudness of late, newest first and 0 to 1, and how far the wait for silence has come.
    case room([Double], quiet: Double)
    /// How far the sound has come, 0 to 1.
    case progress(Double)
}

enum ListenerRenderer {
    static let skin = SIMD3<Float>(0.60, 0.58, 0.74)
    static let edge = SIMD3<Float>(0.96, 0.46, 0.72)
    static let phones = SIMD3<Float>(0.90, 0.86, 1.0)
    static let glow = SIMD3<Float>(0.80, 0.60, 1.0)
    static let calm = SIMD3<Float>(0.30, 0.88, 0.78)
    static let loud = SIMD3<Float>(1.0, 0.56, 0.24)

    private static let head = BrainModel.shared.points.filter { $0.part == .head && $0.position.y > -1.42 }
    private static let nerves = BrainModel.shared.points.filter { $0.part == .nerve && $0.position.y > -1.55 }

    /// The ring's radius and the size of the head inside it.
    static func radius(in size: CGSize) -> CGFloat { min(size.width * 0.40, size.height * 0.40) }

    static func camera(_ look: ListenerLook, in size: CGSize) -> HologramCamera {
        // The head with its headphones fills the inside of the ring.
        HologramCamera(size: size, height: 2.9, distance: 7.5, pose: look.pose, pitch: 0.10,
                       fill: Float(radius(in: size) * 1.52 / size.height))
    }

    static func draw(_ context: GraphicsContext, size: CGSize, look: ListenerLook, ring: ListenerRing?, time: Double?) {
        let camera = camera(look, in: size)
        let unit = Float(radius(in: size)) / 150
        let light = simd_normalize(SIMD3<Float>(-0.45, 0.65, 0.62))
        let zoom = look.pose.zoom
        var batch = DotBatch(colors: 5, unit: unit * 1.05, zoom: zoom)
        let worn = Float(look.worn)

        if look.lit > 0.01 {
            for side: Float in [-1, 1] {
                let (point, _) = camera.project(ListenerModel.ear * [side * 1.25, 1, 1])
                HologramLabel.glow(at: point, radius: CGFloat(unit * 62 * zoom), color: HologramPalette.color(glow),
                                   strength: 0.42 * look.lit, context: context)
            }
        }

        for point in head {
            let fade = min((point.position.y + 1.42) / 0.45, 1)
            let (screen, _) = camera.project(point.position)
            let normal = camera.rotate(point.normal)
            let rim = pow(1 - abs(normal.z), 3)
            var alpha = (0.08 + 0.42 * pow(max(simd_dot(normal, light), 0), 1.3)) * (normal.z > 0 ? 1 : 0.25) + rim * 0.42
            // The skin under the cups.
            let y = (point.position.y - ListenerModel.ear.y) / ListenerModel.cup.x
            let z = (point.position.z - ListenerModel.ear.z) / ListenerModel.cup.y
            if abs(point.position.x) > 0.6, y * y + z * z < 1.15 { alpha *= 1 - 0.85 * worn * Float(look.phones) }
            batch.add(screen, color: rim > 0.42 ? 1 : 0, alpha: alpha * fade, size: 1)
        }

        // The headphones, lifted while they are on their way.
        let lift = SIMD3<Float>(0, (1 - worn) * 0.85, 0)
        for point in ListenerModel.shared.headphones where look.phones > 0.01 {
            let (screen, r) = camera.project(point.position + lift)
            let normal = camera.rotate(point.normal)
            let facing = normal.z > 0
            // The far cup fades behind the head.
            let depth = min(max((r.z + 0.75) / 0.6, 0.38), 1)
            let rim = pow(1 - abs(normal.z), 3)
            var alpha = facing ? 0.16 + 0.62 * pow(max(simd_dot(normal, light), 0), 1.2) + rim * 0.3 : 0.05 + rim * 0.12
            if point.edge > 0 { alpha = facing ? 0.55 + 0.45 * point.edge : 0.16 }
            alpha *= depth * Float(look.phones) * (0.86 + 0.14 * Float(look.lit))
            batch.add(screen, color: point.cup && look.lit > 0.5 ? 3 : 2, alpha: alpha, size: point.edge > 0 ? 2 : 1)
        }

        if look.eyes > 0.01 {
            for dot in ListenerModel.eyes(closed: Float(look.closed)) {
                let (screen, r) = camera.project(dot.position)
                guard r.z > 0 else { continue }
                batch.add(screen, color: dot.iris ? 3 : 2, alpha: dot.strength * Float(look.eyes) * 0.95, size: 1)
            }
        }

        if look.nerve > 0.01 {
            let wave = time.map { Float(($0 * 0.28).truncatingRemainder(dividingBy: 1)) }
            for point in nerves {
                let (screen, _) = camera.project(point.position)
                let signal = wave.map { max(1 - abs(point.shade - $0) / 0.09, 0) } ?? 0.4
                let fade = min((point.position.y + 1.55) / 0.3, 1)
                batch.add(screen, color: 4, alpha: (0.30 + 0.70 * signal) * fade * Float(look.nerve), size: signal > 0.2 ? 3 : 2)
            }
        }
        context.fill(batch.fills([skin, edge, phones, glow, calm]))
        if let ring, look.ring > 0.01 { draw(ring, context, size: size, unit: unit, strength: look.ring) }
    }

    private static func draw(_ ring: ListenerRing, _ context: GraphicsContext, size: CGSize, unit: Float, strength: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let base = radius(in: size)
        let count = 132
        var batch = DotBatch(colors: 3, unit: unit * 1.25)
        func dot(_ angle: Double, _ radius: CGFloat, _ color: Int, _ alpha: Double, _ size: Int) {
            batch.add(CGPoint(x: center.x + radius * CGFloat(sin(angle)), y: center.y - radius * CGFloat(cos(angle))),
                      color: color, alpha: Float(alpha * strength), size: size)
        }
        switch ring {
        case .progress(let progress):
            for index in 0..<count {
                let share = (Double(index) + 0.5) / Double(count)
                let done = share <= progress
                dot(share * 2 * .pi, base, 0, done ? 0.95 : 0.16, done ? 3 : 1)
            }
        case .room(let levels, let quiet):
            for index in 0..<count {
                let share = (Double(index) + 0.5) / Double(count), angle = share * 2 * .pi
                // The limit, filled from the top while it is quiet.
                let filled = share <= quiet
                dot(angle, base, 1, filled ? 0.95 : 0.34, filled ? 3 : 1)
                guard !levels.isEmpty else { continue }
                // Sound comes in at the ears and runs up and down from there, dying away.
                let away = abs(abs(angle - .pi) - .pi / 2) / (.pi / 2)
                let at = away * Double(levels.count - 1), low = Int(at)
                let level = levels[low] + (levels[min(low + 1, levels.count - 1)] - levels[low]) * (at - Double(low))
                let over = level - QuietMeter.calm
                let faded = 1 - 0.55 * away
                if over > 0 {
                    // Past the limit: a stack of dots outwards.
                    for step in 0..<max(Int(over * 16), 1) {
                        dot(angle, base + CGFloat(unit) * (7 + CGFloat(step) * 5.5), 2, faded * (1 - Double(step) * 0.07), 2)
                    }
                } else {
                    dot(angle, base + CGFloat(unit) * CGFloat(over / QuietMeter.calm) * 13 - CGFloat(unit) * 6, 1, 0.5 * faded, 1)
                }
            }
        }
        context.fill(batch.fills([glow, calm, loud]))
    }
}
