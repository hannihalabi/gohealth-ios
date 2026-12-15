import Foundation
import simd

// Run from the repository root with
// swiftc -parse-as-library GoHealth/BrainModel.swift GoHealth/BodyModel.swift Tests/BodyModelTests.swift
@main
enum BodyModelTests {
    static func main() {
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 0.0005) -> Bool { simd_length(a - b) < tolerance }
        let model = BodyModel()
        check((4_000...12_000).contains(model.points.count), "a dense but light model: \(model.points.count) points")
        let skin = model.points.filter { $0.kind == .skin }
        check(skin.allSatisfy { $0.position.y >= BodyModel.bottom && $0.position.y <= BodyModel.top }, "the figure fits the frame")
        check(abs(skin.map(\.position.y).min()! - 0) < 0.01, "standing on the floor")
        let right = skin.filter { $0.position.x > 0.005 }.count, left = skin.filter { $0.position.x < -0.005 }.count
        check(abs(right - left) < skin.count / 30, "symmetric: left \(left), right \(right)")
        for region in BodyRegion.allCases {
            check(model.points.filter { $0.region == region }.count >= 120, "\(region.title) has points")
        }
        check(model.points.filter { $0.kind == .heart }.allSatisfy { BodyModel.shapes[3].ellipsoid.contains($0.position) },
              "the heart sits inside the chest")

        // At rest nothing moves.
        for (segment, carried) in BodyModel.pose(0.3, amount: 0) {
            check(near(carried.matrix * [0.1, 0.5, 0.2] + carried.shift, [0.1, 0.5, 0.2]), "\(segment) still at rest")
        }
        // Walking, every joint stays attached to the part it hangs from.
        for phase in stride(from: Float(0), to: 1, by: 0.125) {
            let pose = BodyModel.pose(phase)
            for segment in BodyModel.Segment.allCases {
                guard let parent = segment.joint.parent, let mine = pose[segment], let theirs = pose[parent] else { continue }
                let pivot = segment.joint.pivot
                check(near(mine.matrix * pivot + mine.shift, theirs.matrix * pivot + theirs.shift),
                      "\(segment) stays on its joint at \(phase)")
                check(abs(simd_determinant(mine.matrix) - 1) < 0.001, "\(segment) only turns")
            }
            // The legs swing against each other and the arms against the legs.
            let thigh = pose[.thighLeft]!.matrix * [0, -1, 0], arm = pose[.upperArmLeft]!.matrix * [0, -1, 0]
            if phase == 0.25 { check(thigh.z > 0.15 && arm.z < -0.1, "left leg forward, left arm back: \(thigh) \(arm)") }
        }
        print("Body model tests passed: \(model.points.count) points.")
    }
}
