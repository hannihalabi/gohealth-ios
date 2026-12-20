import Foundation
import simd

// Run from the repository root with swiftc -parse-as-library GoHealth/HologramCamera.swift GoHealth/BrainModel.swift Tests/BrainModelTests.swift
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
        // A chosen region comes to the middle of the picture, closer than at rest, with its label's point facing the viewer.
        // So on Grounding's page, with the whole bust, and on Återhämtning, with the head in a lower picture.
        for (crop, size) in [(BrainCrop.bust, CGSize(width: 350, height: 390)), (.head, CGSize(width: 350, height: 300))] {
            func camera(_ pose: HologramPose) -> HologramCamera {
                HologramCamera(size: size, height: crop.height, distance: 7.5, pose: pose, pitch: 0.14)
            }
            for point in model.points where point.position.y > crop.bottom {
                // The neck and the shoulders have faded out at the very bottom, so only the top and the sides count.
                let (on, _) = camera(crop.resting).project(point.position)
                check(on.x >= 0 && on.x <= size.width && on.y >= 0, "at rest the \(crop) fits: \(on)")
            }
            for region in BrainRegion.allCases {
                let seen = camera(region.pose)
                let points = model.anchors[region]!.map { seen.project($0).0 }
                let middle = CGPoint(x: points.map(\.x).reduce(0, +) / CGFloat(points.count), y: points.map(\.y).reduce(0, +) / CGFloat(points.count))
                check(abs(middle.x - size.width / 2) < 50 && abs(middle.y - size.height / 2) < 30, "\(region.title) in the middle: \(middle)")
                check(region.pose.zoom > 1.3 && points.allSatisfy { seen.visibility($0) == 1 }, "\(region.title) closer, and it shows")
            }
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
