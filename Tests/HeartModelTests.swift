import CoreGraphics
import Foundation
import simd

// Run from the repository root with
// swiftc -parse-as-library GoHealth/HologramCamera.swift GoHealth/BrainModel.swift GoHealth/HeartModel.swift Tests/HeartModelTests.swift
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
            let parts = model.points.filter { measure.organ == .heart ? $0.kind == .heart : $0.kind == .lung || $0.kind == .airway }
            let nearest = parts.map { simd_distance($0.position, measure.anchor) }.min() ?? 1
            check(nearest < 0.015, "\(measure.title) points at its part: \(measure.anchor), \(nearest) away")
        }
        // A chosen label brings its organ to the middle of the picture, closer than at rest and whole.
        let size = CGSize(width: 350, height: 420)
        func camera(_ pose: HologramPose) -> HologramCamera {
            HologramCamera(size: size, height: HeartModel.top - HeartModel.bottom, distance: 1.65, pose: pose, pitch: 0.1, fill: 0.92)
        }
        func extent(_ parts: [HeartModel.Point], _ camera: HologramCamera) -> CGRect {
            let on = parts.map { camera.project($0.position).0 }
            let (xs, ys) = (on.map(\.x), on.map(\.y))
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
        let whole = extent(model.points, camera(HeartModel.resting))
        // The neck, the arms and their vessels fade out above and below, so only the width counts.
        check(whole.minX >= 0 && whole.maxX <= size.width, "at rest the chest fits: \(whole)")
        check(camera(HeartModel.resting).visibility(CGPoint(x: 1, y: 1)) == 1, "and nothing fades at its edges")
        for measure in CirculationMeasure.allCases {
            let organ = measure.organ == .heart ? heart : lungs
            let near = extent(organ, camera(measure.pose)), far = extent(organ, camera(HeartModel.resting))
            check(abs(near.midX - size.width / 2) < 20 && abs(near.midY - size.height / 2) < 48, "\(measure.title): the organ in the middle, \(near)")
            check(near.height > far.height * (measure.organ == .heart ? 1.9 : 1.2), "\(measure.title): closer, \(near.height) from \(far.height)")
            check(near.minX > 0 && near.maxX < size.width && near.minY > 0 && near.maxY < size.height, "\(measure.title): the whole organ shows")
            let (point, _) = camera(measure.pose).project(measure.anchor)
            check(camera(measure.pose).visibility(point) == 1, "\(measure.title): its point shows, at \(point)")
            if measure.organ == .lungs { check(point.x > 128, "\(measure.title): right of its label, at \(point)") }
        }
        let heights = CirculationMeasure.allCases.filter { $0.organ == .heart }.map(\.height)
        check(heights == heights.sorted() && CirculationMeasure.maxPulse.height < CirculationMeasure.restingPulse.height,
              "the heart's labels from the ceiling, maxpuls, to the floor, vilopuls")
        print("Heart model tests passed: \(model.points.count) points.")
    }
}
