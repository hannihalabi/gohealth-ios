import Foundation
import simd

// Run from the repository root with
// swiftc -parse-as-library GoHealth/BrainModel.swift GoHealth/HeartModel.swift Tests/HeartModelTests.swift
@main
enum HeartModelTests {
    static func main() {
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        let model = HeartModel()
        check((6_000...12_000).contains(model.points.count), "a dense but light model: \(model.points.count) points")
        let thorax = HeartModel.thorax
        let heart = model.points.filter { $0.kind == .heart }
        check(heart.count > 600 && heart.allSatisfy { thorax.contains($0.position) }, "the heart sits inside the chest")
        // The heart lies left of the middle, its tip further left and lower than its base.
        let tip = heart.max { $0.position.x < $1.position.x }!.position
        check(tip.x > 0.05 && tip.y < HeartModel.heartCenter.y, "the tip points left and down: \(tip)")
        let lungs = model.points.filter { $0.kind == .lung }
        // The tops of the lungs rise a little above the ribs into the base of the neck, as they do.
        check(lungs.allSatisfy { point in HeartModel.skin.contains { $0.contains(point.position) } }, "the lungs sit inside the body")
        check(lungs.filter { $0.position.x < 0 }.count > lungs.filter { $0.position.x > 0 }.count,
              "the right lung is the larger, the left leaves room for the heart")
        check(lungs.allSatisfy { (0...1).contains($0.phase) }, "lung heights from 0 to 1, for filling")
        for region in CirculationRegion.allCases {
            check(model.points.filter { $0.region == region }.count >= 300, "\(region.title) has points")
        }
        // Every vessel runs the way the blood flows: arteries away from the heart, veins towards it.
        for vessel in HeartModel.arteries {
            check(simd_distance(vessel.path.first!, HeartModel.heartCenter) < simd_distance(vessel.path.last!, HeartModel.heartCenter),
                  "an artery leaves the heart")
        }
        let atrium = HeartModel.chambers[2].center
        for vessel in HeartModel.veins {
            check(simd_distance(vessel.path.last!, atrium) <= simd_distance(vessel.path.first!, atrium), "a vein returns to the heart")
        }
        check(HeartModel.vessels.allSatisfy { $0.length > 0.03 }, "no vessel too short to see")
        // Each label points at its own part: the heart's at the heart, the lungs' into a lung or the windpipe.
        for measure in CirculationMeasure.allCases {
            for anchor in measure.anchors {
                let parts = model.points.filter { measure.organ == .heart ? $0.kind == .heart : $0.kind == .lung || $0.kind == .airway }
                let nearest = parts.map { simd_distance($0.position, anchor) }.min() ?? 1
                check(nearest < 0.015, "\(measure.title) points at its part: \(anchor), \(nearest) away")
            }
        }
        let heights = CirculationMeasure.allCases.filter { $0.organ == .heart }.map(\.height)
        check(heights == heights.sorted() && CirculationMeasure.maxPulse.height < CirculationMeasure.restingPulse.height,
              "the heart's labels from the ceiling, maxpuls, to the floor, vilopuls")
        print("Heart model tests passed: \(model.points.count) points.")
    }
}
