import Foundation
import simd

// Run from the repository root with swiftc -parse-as-library GoHealth/HologramCamera.swift GoHealth/BrainModel.swift
// GoHealth/ListenerModel.swift GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/SleepModel.swift Tests/SleepModelTests.swift
@main
enum SleepModelTests {
    static func main() {
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }
        let model = SleepModel()
        check((8_000...15_000).contains(model.points.count), "a dense but light model: \(model.points.count) points")

        // Lying on the back: the face up, the crown to the left and the feet to the right, nothing stretched.
        let nose = SleepModel.lay([0, -0.14, 1.08]), crown = SleepModel.lay([0, 1.2, -0.08]), neck = SleepModel.lay([0, -1.4, -0.12])
        check(nose.y > 0.9 && crown.x < -1 && neck.x > 1 && neck.y < crown.y, "the head lies down, raised a little by the pillow")
        let (a, b) = (SIMD3<Float>(0.3, 0.7, -0.2), SIMD3<Float>(-0.5, -0.1, 0.9))
        check(abs(simd_distance(SleepModel.lay(a), SleepModel.lay(b)) - simd_distance(a, b)) < 1e-5, "laid down without changing shape")

        // The back of the head rests on the pillow, neither in the air nor through it.
        let skin = model.points.filter { $0.kind == .skin && abs($0.position.z) < 0.3 && $0.position.x < 0.4 }
        let lowest = skin.min { $0.position.y < $1.position.y }!.position
        let gap = lowest.y - SleepModel.pillowTop(lowest.x, lowest.z)
        check((-0.2...0.04).contains(gap), "the head rests on the pillow: \(gap)")

        // The parts are inside the head, and so are the paths out to the cortex.
        func upright(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let c = cos(Float(0.20)), s = sin(Float(0.20))
            let along: Float = p.x * c - p.y * s, up: Float = p.x * s + p.y * c
            return SIMD3<Float>(-p.z, -along, up)
        }
        check(simd_distance(upright(SleepModel.lay(a)), a) < 1e-5, "and back up again")
        func inside(_ p: SIMD3<Float>) -> Bool { BrainModel.head.contains { $0.contains(upright(p)) } }
        for part in SleepPart.allCases {
            check(SleepPart(part.stage) == part, "\(part) and its stage")
            check(SleepModel.centers[part].map { inside(SleepModel.lay($0)) } == true, "\(part) inside the head")
            check(SleepModel.anchors[part]?.allSatisfy { inside(SleepModel.lay($0)) } == true, "\(part)'s label points inside the head")
        }
        check(SleepPart(.unspecified) == nil, "unspecified sleep has no part")
        check(model.points.filter { $0.kind == .core }.allSatisfy { inside($0.position) }, "the deep parts inside the head")
        check(model.paths.count == 30 && model.paths.allSatisfy { $0.points.allSatisfy(inside) }, "the paths stay in the head")
        check(Set(model.points.filter { $0.kind == .cortex }.map(\.band)) == Set(0..<SleepModel.bands), "every band of the cortex has dots")
        check(inside(SleepModel.eye + (SleepModel.lay([0, 0, 0]) - SleepModel.eye) * 0.05), "the eye in the face")
        check(model.points.filter { $0.kind == .profile }.count > 100, "a clear profile")

        // At rest the face fits; a chosen part comes to the middle and closer.
        let size = CGSize(width: 342, height: 262)
        func camera(_ pose: HologramPose) -> HologramCamera {
            HologramCamera(size: size, height: SleepModel.height, distance: 7.5, pose: pose, pitch: 0.13, fill: 0.98)
        }
        for point in model.points where [.skin, .profile, .cortex].contains(point.kind) && point.position.x < 1 {
            let (on, _) = camera(SleepModel.resting).project(point.position)
            check(on.x > 40 && on.x < size.width && on.y > 0 && on.y < size.height, "at rest the head fits: \(on)")
        }
        for part in SleepPart.allCases {
            let (on, _) = camera(part.pose).project(SleepModel.lay(SleepModel.centers[part]!))
            check(abs(on.x - size.width / 2) < 2 && abs(on.y - size.height / 2) < 2 && part.pose.zoom > 1.3, "\(part) in the middle and closer: \(on)")
        }

        // The night: 10 hours from 22, light, deep, awake and REM, two and a half hours each.
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func segment(_ from: Double, _ to: Double, _ stage: SleepStage) -> SleepSegment {
            SleepSegment(start: start.addingTimeInterval(from * 3600), end: start.addingTimeInterval(to * 3600), stage: stage)
        }
        let night = [segment(0, 2.5, .light), segment(2.5, 5, .deep), segment(5, 7.5, .awake), segment(7.5, 10, .rem)]
        check(SleepPlay.stage(night, at: 0) == .light && SleepPlay.stage(night, at: 0.3) == .deep, "the stage at a moment")
        check(SleepPlay.stage(night, at: 0.6) == .awake && SleepPlay.stage(night, at: 1) == .rem && SleepPlay.stage(night, at: 7) == .rem, "to the last moment")
        check(SleepPlay.stage([], at: 0.5) == nil, "no night, no stage")
        check(SleepPlay.weights(night, at: 0.4) == [1, 0, 0, 0], "one part at work: the cortex in deep sleep")
        let soft = SleepPlay.weights(night, at: 0.25)
        check(soft[SleepPart.thalamus.rawValue] > 0 && soft[SleepPart.cortex.rawValue] > 0 && abs(soft.reduce(0, +) - 1) < 1e-5, "a soft change")
        check(SleepPlay.weights([segment(0, 7, .unspecified)], at: 0.5) == [0, 0, 0, 0], "no stages, nothing lights up")
        for part in SleepPart.allCases {
            for step in 0..<400 {
                let shine = SleepPlay.wave(part, band: step % SleepModel.bands, time: Double(step) * 0.13)
                check((0...1.001).contains(shine), "\(part) shines between 0 and 1: \(shine)")
            }
        }
        // The night over and over: slowly, always forwards, resting at the changes, and back from a moment to its time.
        let pace = SleepPace(night)
        check((40...56).contains(pace.duration), "a night in under a minute: \(pace.duration)")
        check(pace.moment(after: -1) == 0 && pace.moment(after: pace.duration) == 1 && pace.moment(after: 999) == 1, "from falling asleep to waking")
        var before = -1.0
        for step in 0...600 {
            let time = pace.duration * Double(step) / 600, moment = pace.moment(after: time)
            check(moment > before, "forwards at \(time)")
            check(abs(pace.seconds(at: moment) - time) < 0.001, "and back: \(time)")
            before = moment
        }
        let change = pace.seconds(at: 0.25), middle = pace.seconds(at: 0.375)
        check(pace.moment(after: change + 0.2) - 0.25 < (pace.moment(after: middle + 0.2) - 0.375) * 0.7, "slower at a change")
        check(pace.frame(0).focus == 0 && pace.frame(SleepPace.lead).focus == 1 && pace.frame(SleepPace.lead + 5).focus == 1, "it begins softly")
        check(pace.frame(pace.cycle - 0.1) == (1, 0) && pace.frame(pace.cycle + 3).moment == pace.frame(3).moment, "the whole night shows, then again")
        check(pace.frame(-2).focus == 0, "a clock set back does no harm")
        let short = [segment(0, 4, .light), segment(4, 4.05, .awake), segment(4.05, 8, .rem)], shorts = SleepPace(short)
        check(shorts.seconds(at: 4.05 / 8) - shorts.seconds(at: 0.5) > 0.8, "a short awakening is seen")
        check(SleepPace([]).duration == 40, "nothing to play")

        // Deep sleep's wave reaches the back of the head after the forehead.
        func crest(_ band: Int) -> Double { stride(from: 0, to: 2.38, by: 0.01).max { SleepPlay.wave(.cortex, band: band, time: $0) < SleepPlay.wave(.cortex, band: band, time: $1) }! }
        check(crest(5) > crest(0), "the slow wave travels backwards")
        print("Sleep model tests passed: \(model.points.count) points.")
    }
}
