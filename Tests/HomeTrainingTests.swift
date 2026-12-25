import Foundation
import simd

@main
struct HomeTrainingTests {
    static func main() {
        var failures = 0
        func check(_ condition: Bool, _ message: String) {
            if !condition { failures += 1; print("FAILED: \(message)") }
        }

        // Every pose of every exercise is one a body can take, over the floor.
        for exercise in HomeExercise.allCases {
            let poses = (0..<96).map { exercise.pose(at: exercise.period * Double($0) / 96) }
            let joints = poses.map(FigureJoints.init)
            check(joints.allSatisfy { $0.strain < 0.01 }, "\(exercise): the hands and the feet are within reach")
            check(joints.allSatisfy { $0.lowest > 0 }, "\(exercise): nothing goes through the floor, \(joints.map(\.lowest).min()!)")
            check(joints.allSatisfy { $0.head.y > 0.09 }, "\(exercise): nor the head")
            // No jumps, also not where the loop closes.
            let steps = joints.indices.map { index -> Float in
                let next = joints[(index + 1) % joints.count]
                return zip(joints[index].hands + joints[index].ankles, next.hands + next.ankles).map { simd_distance($0, $1) }.max()!
            }
            check(steps.max()! < 0.14, "\(exercise): the movement is one, \(steps.max()!)")
            check(exercise.period > 1 && exercise.period < 7, "\(exercise): a pace to follow")
            check(!exercise.works.isEmpty && !exercise.cue.isEmpty, "\(exercise): says what it trains and how")
            if exercise.gear == .body { if case .none = exercise.load {} else { check(false, "\(exercise): needs nothing") } }
        }
        // What should stand still does: the feet in a squat, the hands in a push-up.
        func spread(_ exercise: HomeExercise, _ point: (FigureJoints) -> SIMD3<Float>) -> Float {
            let points = (0..<48).map { point(FigureJoints(exercise.pose(at: exercise.period * Double($0) / 48))) }
            return points.map { simd_distance($0, points[0]) }.max()!
        }
        for exercise in [HomeExercise.squat, .gobletDumbbell, .gobletKettlebell, .hinge, .row, .swing, .deadlift, .curl, .bridge] {
            check(spread(exercise) { $0.ankles[0] } < 0.01, "\(exercise): the feet stay where they are")
        }
        check(spread(.pushUp) { $0.hands[0] } < 0.01, "the hands stay in a push-up")
        check(spread(.bridge) { $0.shoulders[0] } < 0.05, "the shoulders stay on the floor in a bridge")
        check(spread(.squat) { $0.pelvis } > 0.4 && spread(.curl) { $0.elbows[0] } < 0.08, "down in a squat, and still elbows in a curl")

        // Sessions: something for everything one has at home, of a length one gets done.
        check(Set(HomeSession.all.map(\.id)).count == HomeSession.all.count, "every session has its own id")
        for gear in TrainingGear.allCases {
            check(HomeSession.all.filter { $0.gear == gear }.count >= 2, "\(gear) has a choice")
        }
        for session in HomeSession.all {
            check(session.exercises.allSatisfy { $0.gear == session.gear }, "\(session.id): needs only its own gear")
            check((5...20).contains(session.minutes), "\(session.id): \(session.minutes) minutes")
            let steps = session.steps
            check(steps.first?.kind == .ready && steps.last?.kind == .work, "\(session.id): ready first, and no rest last")
            check(steps.filter { $0.kind == .work }.count == session.rounds * session.exercises.count, "\(session.id): every round whole")
            check(steps.dropFirst().enumerated().allSatisfy { ($0.offset % 2 == 0) == ($0.element.kind == .work) }, "\(session.id): work and rest by turns")
            check(zip(steps, steps.dropFirst()).allSatisfy { $0.kind == .work || $0.exercise == $1.exercise }, "\(session.id): the rest names the next")
        }

        // The clock.
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let session = HomeSession.all[0]
        var clock = SessionClock(session.steps)
        check(!clock.isRunning && clock.remaining(at: start) == 10, "waits to be started")
        clock.start(at: start)
        clock.advance(to: start + 9.9)
        check(clock.index == 0 && abs(clock.remaining(at: start + 9.9) - 0.1) < 0.001, "getting ready")
        clock.advance(to: start + 10)
        check(clock.index == 1 && clock.remaining(at: start + 10) == 30, "the first exercise")
        clock.pause(at: start + 25)
        clock.advance(to: start + 500)
        check(clock.index == 1 && clock.remaining(at: start + 500) == 15 && clock.share(at: start + 500) == 0.5, "nothing passes while paused")
        clock.start(at: start + 500)
        clock.advance(to: start + 516)
        check(clock.index == 2 && clock.remaining(at: start + 516) == 14, "on from where it was")
        clock.skip(1, at: start + 516)
        check(clock.step?.kind == .work && clock.index == 3 && clock.remaining(at: start + 516) == 30, "past the rest")
        clock.skip(-1, at: start + 520)
        check(clock.index == 1 && clock.remaining(at: start + 520) == 30, "and back")
        clock.skip(-1, at: start + 520)
        check(clock.index == 0, "to the very start")
        var late = SessionClock(session.steps)
        late.start(at: start)
        late.advance(to: start + 10 + 30 + 15 + 5)
        check(late.index == 3 && late.remaining(at: start + 60) == 25, "a late tick skips what has gone")
        late.advance(to: start + 100_000)
        check(late.isDone && !late.isRunning && late.step == nil && late.remaining(at: start) == 0, "it ends")
        late.start(at: start)
        late.skip(-1, at: start)
        check(late.isDone && !late.isRunning, "and stays ended")
        var last = SessionClock(session.steps)
        for _ in 0..<40 { last.skip(1, at: start) }
        check(last.isDone, "past the last is the end")

        if failures > 0 { print("\(failures) home training tests failed"); exit(1) }
        print("Home training tests passed: \(HomeExercise.allCases.count) exercises, \(HomeSession.all.count) sessions of \(HomeSession.all.map { String($0.minutes) }.joined(separator: ", ")) minutes.")
    }
}
