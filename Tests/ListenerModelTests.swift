import Foundation
import simd

@main
struct ListenerModelTests {
    static var failures = 0
    static func check(_ condition: Bool, _ message: String, line: Int = #line) {
        if !condition { failures += 1; print("line \(line): \(message)") }
    }

    static func main() {
        let model = ListenerModel.shared
        let cups = model.headphones.filter(\.cup), band = model.headphones.filter { !$0.cup }
        check((3_000...7_000).contains(model.headphones.count), "\(model.headphones.count) dots")
        check(model.headphones.allSatisfy { abs(simd_length($0.normal) - 1) < 0.01 && $0.position.x.isFinite }, "normals")

        // On the head: the band just above the top of it, the cups over the ears and outside the skull.
        func inside(_ p: SIMD3<Float>) -> Bool { BrainModel.head.contains { $0.contains(p, margin: 0.98) } }
        check(!band.contains { inside($0.position) }, "the band goes around the head, not through it")
        let top = band.map(\.position.y).max()!
        check(top > 1.22 && top < 1.45, "the band's top at \(top)")
        let ears = [SIMD3<Float>(0.86, -0.08, -0.08), SIMD3<Float>(-0.86, -0.08, -0.08)]
        for ear in ears {
            let cup = cups.filter { $0.position.x * ear.x > 0 }.map(\.position)
            let middle = cup.reduce(.zero, +) / Float(cup.count)
            check(abs(middle.y - ear.y) < 0.06 && abs(middle.z - ear.z) < 0.06, "a cup over the ear, \(middle)")
            check(cup.map { abs($0.x) }.min()! < 0.86 && cup.map { abs($0.x) }.max()! > 1.05, "from the head outwards")
        }
        // The arms meet the cups.
        let arm = band.map(\.position.y).min()!, shell = cups.map(\.position.y).max()!
        check(arm < shell + 0.06, "the arms reach the cups: \(arm) \(shell)")

        // The eyes lie on the face and the iris goes as they close.
        let open = ListenerModel.eyes(closed: 0), closed = ListenerModel.eyes(closed: 1)
        check(open.contains(where: \.iris) && !closed.contains(where: \.iris), "a closed eye has no iris")
        check(open.allSatisfy { $0.position.z > 0.6 }, "on the front of the face")
        check(ListenerModel.eyes(closed: 0.5).filter(\.iris).count < open.filter(\.iris).count, "the lid passes over the iris")

        // The steps' movements.
        let found = 0.2, on = ListenerMotion.settled(found)
        check(on >= ListenerMotion.glide.upperBound, "the glide under way is finished first")
        check(ListenerMotion.settled(2.5) == 2.5, "already down")
        check(ListenerMotion.settled(3.6) > 4 + ListenerMotion.glide.lowerBound, "gone up again: one more way down")
        for connected in stride(from: 0.0, through: 9, by: 0.05) {
            let settled = ListenerMotion.settled(connected)
            check(settled >= connected && settled - connected < 2.6, "a short wait from \(connected)")
            let before = ListenerMotion.look(.headphones, settled - 0.001, connected: connected, still: false)
            check(before.worn > 0.99 && before.phones > 0.99, "no jump when they settle, from \(connected): \(before.worn)")
        }
        let worn = ListenerMotion.look(.headphones, on + 1, connected: found, still: false)
        check(worn.worn == 1 && worn.lit == 1, "on and lit")
        check(ListenerMotion.look(.headphones, 1, connected: nil, still: true).worn == 1, "still with Reduce Motion")
        check(ListenerMotion.look(.eyes, 0, connected: nil, still: false).closed == 0
              && ListenerMotion.look(.eyes, 3, connected: nil, still: false).closed == 1, "the eyes close")
        let a = ListenerMotion.look(.eyes, 3, connected: nil, still: false), b = ListenerMotion.look(.room, 0, connected: nil, still: false)
        check(ListenerLook.mix(a, b, 0) == a && abs(ListenerLook.mix(a, b, 1).pose.zoom - b.pose.zoom) < 1e-5, "from one step to the next")

        // Everything stays in the picture on a phone, the headphones above the head too.
        for (step, time) in [(ListenerStep.headphones, 0.36), (.headphones, 3), (.eyes, 3), (.room, 1), (.listening, 1)] {
            let look = ListenerMotion.look(step, time, connected: nil, still: false)
            let size = CGSize(width: 353, height: 470)
            let radius = min(size.width * 0.40, size.height * 0.40)
            let camera = HologramCamera(size: size, height: 2.9, distance: 7.5, pose: look.pose, pitch: 0.10,
                                        fill: Float(radius * 1.52 / size.height))
            let lift = SIMD3<Float>(0, Float(1 - look.worn) * 0.85, 0)
            let screen = model.headphones.map { camera.project($0.position + lift).0 }
            check(screen.allSatisfy { $0.x > 0 && $0.x < size.width && $0.y > 0 && $0.y < size.height }, "\(step) at \(time) is cut off")
        }

        guard failures == 0 else { print("\(failures) listener checks failed."); exit(1) }
        print("Listener model tests passed.")
    }
}
