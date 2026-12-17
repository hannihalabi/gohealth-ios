import Foundation
import simd

// Run from the repository root with swiftc -parse-as-library GoHealth/BrainModel.swift Tests/BrainModelTests.swift
@main
enum BrainModelTests {
    static func main() {
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        let model = BrainModel()
        let cranium = BrainModel.head[0], neck = BrainModel.head[8]
        func insideHead(_ p: SIMD3<Float>) -> Bool { BrainModel.head.contains { $0.contains(p) } }

        check((6_000...13_000).contains(model.points.count), "a dense but light model: \(model.points.count) points")
        let brain = model.points.filter { $0.part != .head && $0.part != .nerve }
        check(brain.allSatisfy { insideHead($0.position) }, "the brain stays inside the head")
        check(model.points.filter { $0.part == .cortex }.allSatisfy { cranium.contains($0.position, margin: 0.97) },
              "the cortex sits inside the skull with room for it")
        check(model.points.filter { $0.part == .nerve && $0.position.y > -1.6 }.allSatisfy { insideHead($0.position) },
              "the vagus nerves run inside the neck")
        check(model.points.filter { $0.part == .head }.allSatisfy { $0.position.y > BrainModel.bottom }, "the bust is cut at the shoulders")
        check(model.points.map(\.position.y).max()! <= BrainModel.top + 0.02, "nothing above the top of the head")
        _ = neck

        for region in BrainRegion.allCases {
            let count = model.points.filter { $0.region == region }.count
            check(count >= 100, "\(region.title) has points: \(count)")
            check(model.anchors[region]?.allSatisfy(insideHead) == true, "\(region.title)'s labels point inside the head")
        }
        // Symmetric: as many points on each side of the midline, within a few per cent.
        let right = model.points.filter { $0.position.x > 0.01 }.count, left = model.points.filter { $0.position.x < -0.01 }.count
        check(abs(right - left) < model.points.count / 25, "left \(left), right \(right)")

        // A quarter of the chapter lights each of the four regions in turn, at once and never part of the way.
        check(BrainRegion.allCases.count == 4, "four regions")
        check(BrainRegion.allCases.map { $0.activation(0) } == [0, 0, 0, 0], "nothing before listening")
        check(BrainRegion.allCases.map { $0.activation(0.2499) } == [0, 0, 0, 0], "not yet a quarter")
        check(BrainRegion.allCases.map { $0.activation(0.25) } == [1, 0, 0, 0], "a quarter: the amygdala")
        check(BrainRegion.allCases.map { $0.activation(0.7) } == [1, 1, 0, 0], "under three quarters: two")
        check(BrainRegion.allCases.map { $0.activation(0.75) } == [1, 1, 1, 0], "three quarters: three")
        check(BrainRegion.allCases.allSatisfy { $0.activation(1.4) == 1 }, "all lit at the goal and past it")
        check(BrainModel.fold([0.3, 0.4, 0.1]) >= -1 && BrainModel.fold([0.3, 0.4, 0.1]) <= 1, "folds between -1 and 1")
        print("Brain model tests passed: \(model.points.count) points.")
    }
}
