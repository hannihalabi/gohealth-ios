import Foundation
import simd

/// The four parts of the brain behind a night's stages, one for each lane in the night's chart.
enum SleepPart: Int, CaseIterable, Identifiable, Hashable {
    case cortex, thalamus, brainstem, hypothalamus

    var id: Int { rawValue }

    /// The stage it is behind.
    var stage: SleepStage {
        switch self {
        case .cortex: .deep
        case .thalamus: .light
        case .brainstem: .rem
        case .hypothalamus: .awake
        }
    }

    init?(_ stage: SleepStage) {
        guard let part = Self.allCases.first(where: { $0.stage == stage }) else { return nil }
        self = part
    }

    var organ: String {
        switch self {
        case .cortex: "Hjärnbarken"
        case .thalamus: "Talamus"
        case .brainstem: "Hjärnstammen"
        case .hypothalamus: "Hypotalamus"
        }
    }

    /// What happens there during the stage, shown when its label is chosen.
    var text: String {
        switch self {
        case .cortex:
            "Långsamma vågor sveper över hjärnbarken. Kroppen repareras och dagens minnen lagras, mest under nattens första timmar."
        case .thalamus:
            "Talamus stänger ute ljud och ljus och skickar korta vågor till hjärnbarken, så kallade sömnspolar."
        case .brainstem:
            "REM styrs från hjärnstammen. Du drömmer och hjärnan är nästan lika aktiv som när du är vaken, mest mot morgonen."
        case .hypothalamus:
            "Hypotalamus växlar mellan sömn och vakenhet. Några korta uppvaknanden per natt är normalt."
        }
    }

    /// How the hologram is seen while the part is chosen: the part in the middle and closer, turned to show it.
    var pose: HologramPose {
        let center = SleepModel.lay(SleepModel.centers[self]!)
        return switch self {
        case .cortex: HologramPose(yaw: -0.75, center: center, zoom: 1.4)
        case .thalamus: HologramPose(yaw: 0.35, center: center, zoom: 1.7)
        case .brainstem: HologramPose(yaw: 0.3, center: center, zoom: 1.7)
        case .hypothalamus: HologramPose(yaw: 0.15, center: center, zoom: 1.8)
        }
    }
}

/**
 Sömn's sleeping head as points: the head from `BrainModel`, laid down on a pillow with its eyes closed, and inside the
 brain the parts that make each stage of sleep. Built once. Foundation and simd only, so the tests can check with swiftc.
 In `BrainModel`'s units, about a decimetre, with x along the bed towards the feet, y up and z out of the picture.
 */
struct SleepModel {
    enum Kind: UInt8 {
        case skin, profile, lash, cortex, tissue, pillow, seam, core
    }

    struct Point {
        var position: SIMD3<Float>
        /// Out of the surface; zero inside a volume.
        var normal: SIMD3<Float>
        /// 0 in a fold, 1 on a ridge or a seam.
        var shade: Float
        var kind: Kind
        /// For the cortex, which of `bands` it belongs to, from the forehead to the back of the head.
        var band: Int = 0
        /// For a core, its part.
        var part: SleepPart? = nil
    }

    /// A nerve path from a deep part out to the cortex, that signals run along.
    struct Path {
        let part: SleepPart
        /// From the part (0) to the cortex (1).
        let points: [SIMD3<Float>]
    }

    let points: [Point]
    let paths: [Path]

    static let shared = SleepModel()

    /// The slow waves of deep sleep start at the forehead and travel backwards, a band at a time.
    static let bands = 14
    /// The lowest and highest that show: the pillow's underside and the nose.
    static let height: Float = 2.80
    /// Nearly from the side, so the sleeping face reads as a profile.
    static let resting = HologramPose(yaw: -0.16, center: [0.05, -0.21, 0], zoom: 1)

    /// The parts' middles, in the upright head.
    static let centers: [SleepPart: SIMD3<Float>] = [
        .cortex: [0, 0.38, 0.05], .thalamus: [0, 0.16, -0.04], .brainstem: [0, -0.24, -0.15], .hypothalamus: [0, 0.00, 0.13],
    ]
    /// Where the labels point, in the upright head: one per side for the paired parts.
    static let anchors: [SleepPart: [SIMD3<Float>]] = [
        .cortex: [[0.34, 0.66, 0.34], [-0.34, 0.66, 0.34]], .thalamus: [[0.12, 0.16, -0.04], [-0.12, 0.16, -0.04]],
        .brainstem: [[0, -0.24, -0.15]], .hypothalamus: [[0, 0.00, 0.13]],
    ]

    static let thalami = [Ellipsoid(center: [0.12, 0.16, -0.04], radii: [0.085, 0.085, 0.16]),
                          Ellipsoid(center: [-0.12, 0.16, -0.04], radii: [0.085, 0.085, 0.16])]
    static let pons = Ellipsoid(center: [0, -0.24, -0.15], radii: [0.15, 0.17, 0.14])
    static let hypothalamus = Ellipsoid(center: [0, 0.00, 0.13], radii: [0.08, 0.06, 0.08])

    /// How far the pillow raises the head.
    private static let raise: Float = 0.20

    /// The eye nearest the viewer, behind its closed lid.
    static let eye = lay([-ListenerModel.eye.x, ListenerModel.eye.y, ListenerModel.face(ListenerModel.eye.x, ListenerModel.eye.y)])

    /// From the upright head to the one lying on its back, its crown to the left.
    static func lay(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let x = -p.y, y = p.z
        let c = cos(raise), s = sin(raise)
        // A step at a time: older compilers give up on long expressions.
        let along: Float = x * c + y * s
        let up: Float = y * c - x * s
        return SIMD3<Float>(along, up, -p.x)
    }

    init() {
        var random = SplitMix(seed: 0x736C_6565)
        var points: [Point] = []
        points.reserveCapacity(11_000)

        for point in BrainModel.shared.points where point.part != .nerve && point.part != .core {
            guard point.position.y > -1.62 else { continue }
            let position = Self.lay(point.position), normal = Self.lay(point.normal)
            switch point.part {
            case .head:
                // The nose follows the line of the profile.
                if abs(point.position.x) < 0.14, point.position.y < 0.9, point.position.z > Self.profileDepth(point.position.y) + 0.004 { continue }
                points.append(Point(position: position, normal: normal, shade: 1, kind: .skin))
            case .cortex:
                let along = (0.67 - point.position.z) / 1.42
                points.append(Point(position: position, normal: normal, shade: point.shade, kind: .cortex,
                                    band: min(max(Int(along * Float(Self.bands)), 0), Self.bands - 1)))
            default:
                points.append(Point(position: position, normal: normal, shade: point.shade, kind: .tissue))
            }
        }
        for position in Self.profile() {
            points.append(Point(position: Self.lay(position), normal: Self.lay([0, 0, 1]), shade: 1, kind: .profile))
        }
        for dot in ListenerModel.eyes(closed: 1) where !dot.iris {
            points.append(Point(position: Self.lay(dot.position), normal: Self.lay([0, 0, 1]), shade: dot.strength, kind: .lash))
        }

        // The deep parts as small clouds.
        for (shape, part, count) in [(Self.thalami[0], SleepPart.thalamus, 130), (Self.thalami[1], .thalamus, 130),
                                     (Self.pons, .brainstem, 190), (Self.hypothalamus, .hypothalamus, 90)] {
            for _ in 0..<count {
                var unit: SIMD3<Float>
                repeat {
                    unit = [random.next(-1, 1), random.next(-1, 1), random.next(-1, 1)]
                } while simd_length_squared(unit) > 1
                points.append(Point(position: Self.lay(shape.center + unit * shape.radii), normal: .zero,
                                    shade: 1 - simd_length(unit) * 0.5, kind: .core, part: part))
            }
        }
        Self.pillow(&points)
        self.points = points

        // Paths that fan out from each deep part to the cortex above it.
        var paths: [Path] = []
        for part in [SleepPart.thalamus, .brainstem, .hypothalamus] {
            let from = Self.centers[part]!
            for index in 0..<10 {
                let step: Float = (Float(index) + 0.5) / 10
                let angle: Float = step * 3.896 - 0.38
                let side: Float = index % 2 == 0 ? 1 : -1
                let high: Float = 0.37 + 0.36 * sin(angle), deep: Float = -0.04 + 0.54 * cos(angle)
                let to = SIMD3<Float>(side * 0.30, high, deep)
                let middle = (from + to) / 2 + SIMD3<Float>(side * 0.10, 0.02, 0)
                paths.append(Path(part: part, points: (0..<26).map { Self.lay(BrainModel.curve([from, middle, to], Float($0) / 25)) }))
            }
        }
        self.paths = paths
    }

    /// The face from the side down the middle of the upright head, as height and distance out of it: the forehead, the
    /// bridge and the tip of the nose, the lips, the chin and the throat.
    private static let face: [SIMD2<Float>] = [
        [1.12, 0.35], [0.95, 0.60], [0.75, 0.77], [0.52, 0.87], [0.30, 0.915], [0.18, 0.91], [0.06, 0.875], [-0.08, 0.945],
        [-0.20, 1.03], [-0.275, 1.075], [-0.325, 1.055], [-0.345, 0.985], [-0.365, 0.93], [-0.42, 0.925], [-0.455, 0.952],
        [-0.495, 0.942], [-0.515, 0.912], [-0.545, 0.934], [-0.585, 0.928], [-0.625, 0.875], [-0.69, 0.862], [-0.76, 0.845],
        [-0.83, 0.78], [-0.88, 0.68], [-0.93, 0.54], [-1.00, 0.42], [-1.10, 0.37], [-1.30, 0.355], [-1.50, 0.34],
    ]

    /// The line as evenly spread dots.
    static func profile() -> [SIMD3<Float>] {
        let path = face.map { SIMD3<Float>(0, $0.x, $0.y) }
        var dots: [SIMD3<Float>] = []
        for step in 0...3_000 {
            let point = BrainModel.curve(path, Float(step) / 3_000)
            if let last = dots.last, simd_distance(point, last) < 0.024 { continue }
            dots.append(point)
        }
        return dots
    }

    /// How far out of the head the line is at a height.
    static func profileDepth(_ y: Float) -> Float {
        guard let below = face.firstIndex(where: { $0.x <= y }), below > 0 else { return y > face[0].x ? 0 : face[face.count - 1].y }
        let (a, b) = (face[below - 1], face[below])
        let share: Float = (a.x - y) / (a.x - b.x)
        return a.y + (b.y - a.y) * share
    }

    // MARK: The pillow

    static let pillowCenter = SIMD3<Float>(-0.10, -1.22, 0)
    static let pillowHalf = SIMD3<Float>(1.22, 0.30, 1.12)

    /// How thick the pillow is over and under its seam at a point, 0 at its edge.
    private static func thickness(_ u: Float, _ v: Float) -> Float {
        pow(max(1 - pow(abs(u), 3.2), 0), 0.55) * pow(max(1 - pow(abs(v), 3.2), 0), 0.55)
    }

    /// Its upper side, with the hollow the head makes.
    static func pillowTop(_ x: Float, _ z: Float) -> Float {
        let u = (x - pillowCenter.x) / pillowHalf.x, v = (z - pillowCenter.z) / pillowHalf.z
        let dx = (x + 0.20) / 0.62, dz = z / 0.60
        return pillowCenter.y + pillowHalf.y * thickness(u, v) * (1 - 0.35 * exp(-(dx * dx + dz * dz)))
    }

    private static func pillow(_ points: inout [Point]) {
        let columns = 52, rows = 40
        for row in 0..<rows {
            for column in 0..<columns {
                let shift: Float = row % 2 == 0 ? 0.25 : 0.75
                let u: Float = (Float(column) + shift) / Float(columns) * 2 - 1
                let v: Float = (Float(row) + 0.5) / Float(rows) * 2 - 1
                // Softly rounded corners.
                guard pow(abs(u), 5) + pow(abs(v), 5) < 1 else { continue }
                let x = pillowCenter.x + u * pillowHalf.x, z = pillowCenter.z + v * pillowHalf.z
                let y = pillowTop(x, z), step: Float = 0.02
                let across: Float = pillowTop(x - step, z) - pillowTop(x + step, z)
                let along: Float = pillowTop(x, z - step) - pillowTop(x, z + step)
                let slope = SIMD3<Float>(across, 2 * step, along)
                points.append(Point(position: [x, y, z], normal: simd_normalize(slope), shade: 0.5, kind: .pillow))
                if row % 2 == 0, column % 2 == 0 {
                    points.append(Point(position: [x, pillowCenter.y - pillowHalf.y * 0.8 * thickness(u, v), z],
                                        normal: [0, -1, 0], shade: 0.3, kind: .pillow))
                }
            }
        }
        for index in 0..<260 {
            let angle = Float(index) / 260 * 2 * .pi
            let c = cos(angle), s = sin(angle)
            let u = copysign(pow(abs(c), 0.4), c), v = copysign(pow(abs(s), 0.4), s)
            points.append(Point(position: pillowCenter + [u * pillowHalf.x, 0, v * pillowHalf.z], normal: simd_normalize([c, 0, s]),
                                shade: 1, kind: .seam))
        }
    }
}

// MARK: - The night

/// How a night is played: which part of the brain is at work at each moment.
enum SleepPlay {
    /// The stage at a moment, 0 at falling asleep and 1 at waking.
    static func stage(_ timeline: [SleepSegment], at moment: Double) -> SleepStage? {
        guard let start = timeline.first?.start, let end = timeline.map(\.end).max(), end > start else { return nil }
        let time = start.addingTimeInterval(end.timeIntervalSince(start) * min(max(moment, 0), 1))
        return timeline.last { $0.start <= time && time < $0.end }?.stage ?? timeline.last { $0.start <= time }?.stage
    }

    /// How much each part is at work, in `SleepPart`'s order: one at a time, with a soft change from one to the next.
    static func weights(_ timeline: [SleepSegment], at moment: Double) -> [Float] {
        var weights = [Float](repeating: 0, count: SleepPart.allCases.count)
        let reach = 0.008, steps = 5
        for step in 0..<steps {
            let offset = (Double(step) / Double(steps - 1) * 2 - 1) * reach
            if let part = stage(timeline, at: moment + offset).flatMap(SleepPart.init) { weights[part.rawValue] += 1 / Float(steps) }
        }
        return weights
    }

    /// How strongly a band of the cortex shines at `time`, 0 to 1, with a part at work: the wide, slow waves of deep
    /// sleep from the forehead and back; short bursts in light sleep; and the quick, uneven play of REM and of being awake.
    static func wave(_ part: SleepPart, band: Int, time: Double) -> Float {
        let along = Double(band) / Double(SleepModel.bands)
        switch part {
        case .cortex:
            return Float(pow(0.5 + 0.5 * sin(2 * .pi * (time * 0.42 - along * 1.15)), 1.7))
        case .thalamus:
            let phase = (time / 2.6).truncatingRemainder(dividingBy: 1)
            let burst = phase < 0.45 ? pow(sin(.pi * phase / 0.45), 2) : 0
            let ripple = 0.55 + 0.45 * sin(time * 26 - along * 5)
            return Float(0.24 + 0.62 * burst * ripple)
        case .brainstem:
            let slow = sin(time * 7.1 + along * 15), quick = sin(time * 11.3 - along * 23)
            return Float(0.5 + 0.26 * slow + 0.22 * quick)
        case .hypothalamus:
            return Float(0.62 + 0.16 * sin(time * 9.7 + along * 31))
        }
    }
}

/// How the night is played, over and over: slowly, resting a little at every change, so that a short awakening is seen as
/// well as an hour of deep sleep. After waking the whole night shows for a while before it begins again.
struct SleepPace: Equatable {
    /// The seconds before the night begins and after it has ended, when nothing plays.
    static let lead = 1.2, rest = 4.0

    /// Where the stages change, 0 to 1, and when each is reached, in seconds.
    private let moments: [Double]
    private let times: [Double]

    var duration: Double { times[times.count - 1] }
    /// From one beginning to the next.
    var cycle: Double { Self.lead + duration + Self.rest }

    init(_ timeline: [SleepSegment]) {
        var moments = [0.0], raw = [0.0]
        if let start = timeline.first?.start, let end = timeline.map(\.end).max(), end > start {
            let whole = end.timeIntervalSince(start)
            let changes = zip(timeline, timeline.dropFirst()).filter { $0.stage != $1.stage }.map { $1.start }
            for change in changes + [end] {
                let moment = min(change.timeIntervalSince(start) / whole, 1)
                guard let last = moments.last, moment > last else { continue }
                // Every stage gets a second or so, and more the longer it was.
                raw.append(raw[raw.count - 1] + 0.9 + (moment - last) * whole / 60 * 0.06)
                moments.append(moment)
            }
        }
        if moments.count < 2 { (moments, raw) = ([0, 1], [0, 40]) }
        let total = raw[raw.count - 1], scale = min(max(total, 40), 56) / total
        self.moments = moments
        times = raw.map { $0 * scale }
    }

    /// Where in the night it is after so many seconds, 0 to 1.
    func moment(after seconds: Double) -> Double {
        let seconds = min(max(seconds, 0), duration)
        let next = min(max(times.firstIndex { $0 >= seconds } ?? 1, 1), times.count - 1)
        let share = (seconds - times[next - 1]) / (times[next] - times[next - 1])
        let eased = 0.45 * share + 0.55 * share * share * (3 - 2 * share)
        return moments[next - 1] + (moments[next] - moments[next - 1]) * eased
    }

    /// When a moment is reached: the other way around.
    func seconds(at moment: Double) -> Double {
        var low = 0.0, high = duration
        for _ in 0..<32 {
            let middle = (low + high) / 2
            if self.moment(after: middle) < moment { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    /// The moment, and how much the night is playing: 0 while the whole night shows, 1 while it plays.
    func frame(_ elapsed: Double) -> (moment: Double, focus: Double) {
        func soft(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
        let turn = elapsed.truncatingRemainder(dividingBy: cycle), time = turn < 0 ? turn + cycle : turn
        if time < Self.lead { return (0, soft(time / Self.lead)) }
        let played = time - Self.lead
        return played < duration ? (moment(after: played), 1) : (1, 1 - soft((played - duration) / 1.4))
    }
}
