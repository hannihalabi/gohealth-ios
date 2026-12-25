import CoreGraphics
import Foundation
import simd

// Run from the repository root with
// swiftc -parse-as-library GoHealth/HologramCamera.swift GoHealth/BrainModel.swift GoHealth/HeartModel.swift scripts/HeartShape.swift Tests/HeartModelTests.swift
@main
enum HeartModelTests {
    static func main() throws {
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        func box(_ points: [HeartModel.Point]) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
            points.reduce((points[0].position, points[0].position)) { (simd_min($0.0, $1.position), simd_max($0.1, $1.position)) }
        }

        // The app's file is the one the shapes give, and nothing is lost on the way through it.
        let file = try Data(contentsOf: URL(fileURLWithPath: "GoHealth/HeartPoints.bin"))
        let model = HeartModel(file), made = HeartShape.model()
        check(model.data == file, "the file reads and writes the same")
        for kind in [HeartModel.Kind.skin, .bone, .lung, .airway, .windpipe, .heart, .artery, .vein, .pulmonary] {
            check(model[kind].count >= 250, "\(kind) has points")
            check(model[kind].count == made[kind].count && zip(model[kind], made[kind]).allSatisfy {
                simd_distance($0.position, $1.position) < 0.0001 && simd_distance($0.normal, $1.normal) < 0.02 && abs($0.shade - $1.shade) < 0.01
            }, "\(kind): HeartPoints.bin is up to date; else run scripts/make-heart-points.sh")
        }
        let count = model.points.values.reduce(0) { $0 + $1.count }
        check((10_000...18_000).contains(count), "dense enough for clear outlines, light enough to turn: \(count) points")
        check(HeartModel(Data()).points.isEmpty, "a missing file gives an empty picture, not a crash")

        // The heart against the lungs, as in an adult on an X-ray: twelve to fourteen centimetres across and a little under
        // half the width of the lungs, two thirds of it on the left, its tip left, down and forward.
        let heart = box(model[.heart]), lungs = box(model[.lung])
        let across = heart.high.x - heart.low.x, chest = lungs.high.x - lungs.low.x
        check((0.12...0.14).contains(across), "the heart's width: \(across)")
        check((0.42...0.5).contains(across / chest), "the heart against the lungs: \(across / chest)")
        check((0.60...0.72).contains(heart.high.x / across), "two thirds of it on the left: \(heart.high.x / across)")
        let tip = model[.heart].max { simd_dot($0.position, [1, -1, 0.6]) < simd_dot($1.position, [1, -1, 0.6]) }!.position
        check(tip.x > 0.07 && tip.y < HeartModel.heartCenter.y - 0.03 && tip.z > HeartModel.heartCenter.z, "the tip: \(tip)")
        // The lungs reach above the heart to the collarbones and below its middle, and lie round it without meeting it.
        check(lungs.high.y > heart.high.y + 0.14 && lungs.low.y < HeartModel.heartCenter.y - 0.06, "the lungs' height: \(lungs)")
        check(abs(lungs.low.y - HeartModel.lungHeights.lowerBound) < 0.004 && abs(lungs.high.y - HeartModel.lungHeights.upperBound) < 0.004,
              "the heights the lungs fill between: \(lungs.low.y) to \(lungs.high.y)")
        check(model[.lung].allSatisfy { HeartShape.heart($0.position) > 0 }, "the lungs leave room for the heart")
        func volume(_ side: Float) -> Int {
            var inside = 0
            for x in stride(from: Float(0.004), to: 0.146, by: 0.006) {
                for y in stride(from: Float(1.08), to: 1.44, by: 0.006) {
                    for z in stride(from: Float(-0.096), to: 0.08, by: 0.006) where HeartShape.lung([x * side, y, z], side: side) < 0 { inside += 1 }
                }
            }
            return inside
        }
        let right = volume(-1), left = volume(1)
        check(right > left, "the right lung is the larger, the left leaves room for the heart: \(right) and \(left)")
        check(model[.lung].allSatisfy { point in HeartShape.skin.contains { $0.contains(point.position) } }, "the lungs sit inside the body")
        // Every vessel runs the way the blood flows: arteries away from the heart, the great veins into it.
        for vessel in HeartShape.vessels where vessel.kind != .vein {
            let start = HeartShape.heart(vessel.path.first!), end = HeartShape.heart(vessel.path.last!)
            check(start < end, "an artery leaves the heart: \(start) to \(end)")
        }
        for vessel in HeartShape.vessels.filter({ $0.kind == .vein }).prefix(2) {
            check(HeartShape.heart(vessel.path.last!) < 0 && HeartShape.heart(vessel.path.first!) > 0.03, "a great vein enters the heart")
        }

        // Each label points at its own part: the heart's at the heart or the aorta, the lungs' at a lung or the windpipe.
        for measure in CirculationMeasure.allCases {
            let kinds: [HeartModel.Kind] = measure.organ == .heart ? [.heart, .artery] : [.lung, .windpipe]
            let nearest = kinds.flatMap { model[$0] }.map { simd_distance($0.position, measure.anchor) }.min() ?? 1
            check(nearest < 0.015, "\(measure.title) points at its part: \(measure.anchor), \(nearest) away")
        }

        let size = CGSize(width: 350, height: 300)
        func camera(_ pose: HologramPose) -> HologramCamera {
            HologramCamera(size: size, height: HeartModel.height, distance: 1.65, pose: pose, pitch: 0.06, fill: 1)
        }
        func extent(_ parts: [HeartModel.Point], _ camera: HologramCamera) -> CGRect {
            let on = parts.map { camera.project($0.position).0 }
            let (xs, ys) = (on.map(\.x), on.map(\.y))
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
        // At rest the lungs fill most of the picture's height, with room to breathe in, and stand in the middle.
        let whole = extent(model[.lung], camera(HeartModel.resting))
        check(whole.minY > 8 && whole.maxY < 280 && whole.height > 205, "at rest the lungs fill the picture: \(whole)")
        check(abs(whole.midX - size.width / 2) < 8, "in the middle: \(whole)")
        check(camera(HeartModel.resting).visibility(CGPoint(x: 1, y: 1)) == 1, "and nothing fades at its edges")
        // A chosen label brings the heart to the middle, closer and whole, or turns the lungs.
        for measure in CirculationMeasure.allCases {
            let organ = model[measure.organ == .heart ? .heart : .lung]
            let near = extent(organ, camera(measure.pose)), far = extent(organ, camera(HeartModel.resting))
            check(abs(near.midX - size.width / 2) < 20 && abs(near.midY - size.height / 2) < 40, "\(measure.title): the organ in the middle, \(near)")
            check(near.height > far.height * (measure.organ == .heart ? 1.3 : 0.98), "\(measure.title): close, \(near.height) from \(far.height)")
            check(near.minX > 0 && near.maxX < size.width && near.minY > 0 && near.maxY < size.height, "\(measure.title): the whole organ shows")
            let (point, _) = camera(measure.pose).project(measure.anchor)
            check(camera(measure.pose).visibility(point) == 1, "\(measure.title): its point shows, at \(point)")
        }
        let heights = CirculationMeasure.allCases.filter { $0.organ == .heart }.map(\.height)
        check(heights == heights.sorted() && CirculationMeasure.maxPulse.height < CirculationMeasure.restingPulse.height,
              "the heart's labels from the ceiling, maxpuls, to the floor, the resting pulse")
        check(CirculationMeasure.restingPulse.title == "Dagspuls", "the resting pulse awake")
        check(CirculationMeasure.maxPulse.height * size.height - 17 > 70, "and the first clear of the gauge in the corner")
        print("Heart model tests passed: \(count) points.")
    }
}
