import Foundation
import simd

/**
 Träning at home, under Fysisk aktivitet: exercises with one's own weight, dumbbells or a kettlebell, and sessions made of
 them. An exercise is a few key poses of a body, and the poses between are worked out: the hands and the feet are where
 they should be, and the elbows and the knees follow. Foundation and simd only, so the tests can check with swiftc that
 no arm is longer than it is and no foot goes through the floor.
 */
enum TrainingGear: String, CaseIterable {
    case body = "Kroppsvikt"
    case dumbbells = "Hantlar"
    case kettlebell = "Kettlebell"

    var symbol: String {
        switch self {
        case .body: "figure.strengthtraining.functional"
        case .dumbbells: "dumbbell"
        case .kettlebell: "figure.strengthtraining.traditional"
        }
    }

    /// What to have at hand.
    var need: String {
        switch self {
        case .body: "Inga redskap"
        case .dumbbells: "Två hantlar"
        case .kettlebell: "En kettlebell"
        }
    }
}

// MARK: - The body

/// The parts of the figure. The ones an exercise trains are lit.
enum FigurePart: CaseIterable {
    case head, chest, core, hips, shoulders, upperArms, forearms, thighs, shins, feet
}

/// One pose. x is to the figure's left, y up from the floor and z ahead of it, in metres for a person of 1,75.
struct FigurePose {
    /// Left and right, or for a pose that is the same on both sides, one side mirrored.
    struct Pair {
        var left: SIMD3<Float>
        var right: SIMD3<Float>

        init(_ left: SIMD3<Float>, _ right: SIMD3<Float>) { (self.left, self.right) = (left, right) }
        /// Both sides alike; `x` is the distance from the middle.
        init(_ x: Float, _ y: Float, _ z: Float) { self.init([x, y, z], [-x, y, z]) }

        var mirrored: Pair { Pair([-right.x, right.y, right.z], [-left.x, left.y, left.z]) }
    }

    var pelvis: SIMD3<Float>
    /// The back's lean ahead of upright, in radians: 0 stands, half a pi lies on the stomach and minus half a pi on the back.
    var lean: Float
    /// The neck's lean, as the back's when nil.
    var neck: Float?
    var hands: Pair
    /// The ankles.
    var feet: Pair
    /// How far the toes point down from straight ahead, in radians, for the left and the right.
    var toes: SIMD2<Float> = [0, 0]
    /// The way the elbows and the knees bend, for the left; the right is its mirror.
    var elbows: SIMD3<Float> = [0.4, -0.2, -1]
    var knees: SIMD3<Float> = [0.25, 0, 1]

    var mirrored: FigurePose {
        var pose = self
        pose.pelvis.x = -pelvis.x
        pose.hands = hands.mirrored
        pose.feet = feet.mirrored
        pose.toes = [toes.y, toes.x]
        return pose
    }

    /// Between two poses, by way of a third at the middle when there is one: an arm on its way up goes out to the side.
    static func between(_ a: FigurePose, _ b: FigurePose, via: FigurePose?, _ t: Float) -> FigurePose {
        func mix(_ x: SIMD3<Float>, _ m: SIMD3<Float>?, _ y: SIMD3<Float>) -> SIMD3<Float> {
            guard let m else { return x + (y - x) * t }
            let control = 2 * m - (x + y) / 2
            let s = 1 - t
            return s * s * x + 2 * s * t * control + t * t * y
        }
        func mix(_ x: Float, _ m: Float?, _ y: Float) -> Float { mix(SIMD3(x, 0, 0), m.map { SIMD3($0, 0, 0) }, SIMD3(y, 0, 0)).x }
        /// A foot that moves along the floor is lifted a little on the way.
        func step(_ x: SIMD3<Float>, _ m: SIMD3<Float>?, _ y: SIMD3<Float>) -> SIMD3<Float> {
            var foot = mix(x, m, y)
            let way = simd_length(SIMD2(y.x - x.x, y.z - x.z))
            if way > 0.1, min(x.y, y.y) < 0.2 { foot.y += sin(t * .pi) * min(way * 0.15, 0.06) }
            return foot
        }
        return FigurePose(
            pelvis: mix(a.pelvis, via?.pelvis, b.pelvis),
            lean: mix(a.lean, via?.lean, b.lean),
            neck: mix(a.neck ?? a.lean, via.map { $0.neck ?? $0.lean }, b.neck ?? b.lean),
            hands: Pair(mix(a.hands.left, via?.hands.left, b.hands.left), mix(a.hands.right, via?.hands.right, b.hands.right)),
            feet: Pair(step(a.feet.left, via?.feet.left, b.feet.left), step(a.feet.right, via?.feet.right, b.feet.right)),
            toes: a.toes + (b.toes - a.toes) * t,
            elbows: mix(a.elbows, via?.elbows, b.elbows),
            knees: mix(a.knees, via?.knees, b.knees)
        )
    }
}

/// The joints of a pose, with the elbows and the knees worked out from the hands and the feet.
struct FigureJoints {
    static let upperArm: Float = 0.29, forearm: Float = 0.27
    static let thigh: Float = 0.44, shin: Float = 0.43
    static let back: Float = 0.46, foot: Float = 0.16

    let pelvis, chest, neck, head: SIMD3<Float>
    /// Up along the back, and out of the chest.
    let up, front: SIMD3<Float>
    /// Left, then right.
    let shoulders, elbows, hands, hips, knees, ankles, toes: [SIMD3<Float>]
    /// How far the hands and the feet are out of reach; 0 for a pose a body can take.
    let strain: Float

    init(_ pose: FigurePose) {
        up = [0, cos(pose.lean), sin(pose.lean)]
        front = [0, -sin(pose.lean), cos(pose.lean)]
        let neckLean = pose.neck ?? pose.lean
        pelvis = pose.pelvis
        chest = pelvis + up * (Self.back * 0.62)
        neck = pelvis + up * (Self.back + 0.04)
        head = neck + SIMD3(0, cos(neckLean), sin(neckLean)) * 0.155
        let up = up, pelvis = pelvis
        let sides: [Float] = [1, -1]
        shoulders = sides.map { pelvis + up * Self.back + SIMD3($0 * 0.185, 0, 0) }
        hips = sides.map { pelvis - up * 0.02 + SIMD3($0 * 0.095, 0, 0) }
        var strain: Float = 0
        func bend(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ first: Float, _ second: Float, _ way: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
            let whole = to - from
            let length = max(simd_length(whole), 0.001), along = whole / length
            strain = max(strain, length - (first + second))
            // Hardly ever quite straight, so the joint does not snap.
            let reach = min(length, (first + second) * 0.999)
            let share = (first * first - second * second + reach * reach) / (2 * reach)
            let height = max(first * first - share * share, 0).squareRoot()
            var side = way - along * simd_dot(way, along)
            side = simd_length(side) > 0.001 ? simd_normalize(side) : [0, 0, 1]
            return (from + along * share + side * height, from + along * reach)
        }
        var elbows: [SIMD3<Float>] = [], hands = elbows, knees = elbows, ankles = elbows, toes = elbows
        for (index, side) in sides.enumerated() {
            let mirror = SIMD3<Float>(side, 1, 1)
            let arm = bend(shoulders[index], index == 0 ? pose.hands.left : pose.hands.right, Self.upperArm, Self.forearm, pose.elbows * mirror)
            let leg = bend(hips[index], index == 0 ? pose.feet.left : pose.feet.right, Self.thigh, Self.shin, pose.knees * mirror)
            elbows.append(arm.0); hands.append(arm.1); knees.append(leg.0); ankles.append(leg.1)
            let down = pose.toes[index]
            toes.append(leg.1 + SIMD3(side * 0.03, -sin(down) * Self.foot - cos(down) * 0.035, cos(down) * Self.foot))
        }
        (self.elbows, self.hands, self.knees, self.ankles, self.toes) = (elbows, hands, knees, ankles, toes)
        self.strain = strain
    }

    /// The lowest point of the hands, the knees, the elbows and the feet.
    var lowest: Float { (hands + elbows + knees + ankles + toes).map(\.y).min() ?? 0 }
}

// MARK: - Exercises

/// What is held, and how it hangs.
enum TrainingLoad {
    case none
    /// A dumbbell in each hand, along the way ahead or across.
    case dumbbells(across: Bool)
    /// One dumbbell on its end at the chest.
    case dumbbellAtChest
    /// The kettlebell in both hands, or in the left.
    case kettlebell
    case kettlebellAtChest
    case kettlebellInLeft(overhead: Bool)
}

enum HomeExercise: String, CaseIterable {
    case squat, pushUp, lunge, plank, bridge, climber, jack, birdDog
    case gobletDumbbell, hinge, row, shoulderPress, curl, floorPress
    case swing, deadlift, gobletKettlebell, kettlebellPress, march

    var title: String {
        switch self {
        case .squat: "Knäböj"
        case .pushUp: "Armhävning"
        case .lunge: "Utfall bakåt"
        case .plank: "Planka"
        case .bridge: "Höftlyft"
        case .climber: "Bergsklättrare"
        case .jack: "Upphopp isär"
        case .birdDog: "Diagonallyft"
        case .gobletDumbbell, .gobletKettlebell: "Goblet-knäböj"
        case .hinge: "Rumänsk marklyft"
        case .row: "Framåtlutad rodd"
        case .shoulderPress: "Axelpress"
        case .curl: "Bicepscurl"
        case .floorPress: "Golvpress"
        case .swing: "Kettlebellsving"
        case .deadlift: "Marklyft"
        case .kettlebellPress: "Enarmspress"
        case .march: "Marsch med vikt"
        }
    }

    /// What to think of, in one line.
    var cue: String {
        switch self {
        case .squat: "Sätt dig bakåt som på en stol. Hela foten i golvet."
        case .pushUp: "Kroppen rak som en planka. Sätt knäna i golvet om det blir tungt."
        case .lunge: "Långt steg bakåt och rakt ner. Byt ben varje gång."
        case .plank: "Armbågarna under axlarna. Spänn magen och andas lugnt."
        case .bridge: "Tryck hälarna i golvet och lyft höften tills kroppen är rak."
        case .climber: "Dra knäna mot bröstet i jämn takt. Axlarna över händerna."
        case .jack: "Landa mjukt. Gå ut åt sidan i stället för att hoppa om du vill."
        case .birdDog: "Sträck motsatt arm och ben. Håll ryggen stilla."
        case .gobletDumbbell, .gobletKettlebell: "Vikten nära bröstet. Bröstet uppe hela vägen ner."
        case .hinge: "Skjut höften bakåt med rak rygg. Hantlarna nära benen."
        case .row: "Rak rygg. Dra armbågarna bakåt längs sidan."
        case .shoulderPress: "Spänn magen och pressa rakt upp utan att svanka."
        case .curl: "Armbågarna stilla vid sidan. Sänk långsamt."
        case .floorPress: "Pressa rakt upp. Överarmarna nuddar golvet mjukt."
        case .swing: "Kraften kommer från höften, inte armarna. Rak rygg."
        case .deadlift: "Vikten mellan fötterna. Res dig med rak rygg."
        case .kettlebellPress: "Pressa rakt upp med spänd mage. Byt arm halvvägs."
        case .march: "Gå på stället med högt knä. Luta dig inte. Byt hand halvvägs."
        }
    }

    /// "Lår och säte".
    var muscles: String {
        switch self {
        case .squat, .gobletDumbbell, .gobletKettlebell, .lunge: "Lår och säte"
        case .pushUp, .floorPress: "Bröst, axlar och armar"
        case .plank, .march: "Mage och rygg"
        case .bridge: "Säte och baksida lår"
        case .climber: "Mage, axlar och puls"
        case .jack: "Hela kroppen och puls"
        case .birdDog: "Rygg, mage och säte"
        case .hinge, .deadlift: "Säte, baksida lår och rygg"
        case .row: "Rygg och armar"
        case .shoulderPress, .kettlebellPress: "Axlar och armar"
        case .curl: "Framsida överarm"
        case .swing: "Säte, baksida lår och puls"
        }
    }

    var works: Set<FigurePart> {
        switch self {
        case .squat, .gobletDumbbell, .gobletKettlebell, .lunge, .bridge: [.thighs, .hips]
        case .pushUp, .floorPress: [.chest, .shoulders, .upperArms]
        case .plank: [.core]
        case .climber: [.core, .shoulders, .thighs]
        case .jack: [.shoulders, .thighs, .shins]
        case .birdDog: [.core, .hips]
        case .hinge, .deadlift, .swing: [.thighs, .hips, .core]
        case .row: [.chest, .upperArms]
        case .shoulderPress, .kettlebellPress: [.shoulders, .upperArms]
        case .curl: [.upperArms]
        case .march: [.core, .thighs]
        }
    }

    var gear: TrainingGear {
        switch self {
        case .squat, .pushUp, .lunge, .plank, .bridge, .climber, .jack, .birdDog: .body
        case .gobletDumbbell, .hinge, .row, .shoulderPress, .curl, .floorPress: .dumbbells
        case .swing, .deadlift, .gobletKettlebell, .kettlebellPress, .march: .kettlebell
        }
    }

    var load: TrainingLoad {
        switch self {
        case .squat, .pushUp, .lunge, .plank, .bridge, .climber, .jack, .birdDog: .none
        case .gobletDumbbell: .dumbbellAtChest
        case .hinge, .shoulderPress, .curl, .floorPress: .dumbbells(across: true)
        case .row: .dumbbells(across: false)
        case .swing, .deadlift: .kettlebell
        case .gobletKettlebell: .kettlebellAtChest
        case .kettlebellPress: .kettlebellInLeft(overhead: true)
        case .march: .kettlebellInLeft(overhead: false)
        }
    }

    /// The turn it is seen best in: from the side, or from the front for what goes out to the sides.
    var yaw: Float {
        switch self {
        case .jack: 0.25
        case .shoulderPress, .kettlebellPress, .curl: 0.6
        case .march: 0.75
        case .bridge, .floorPress: -1.05
        default: 1.05
        }
    }

    // MARK: Movement

    /// A key pose, the way to the next one and how long it takes.
    struct Frame {
        let pose: FigurePose
        var via: FigurePose?
        let seconds: Double
    }

    /// The movement as a loop of key poses.
    var frames: [Frame] {
        func there(_ a: FigurePose, _ b: FigurePose, via: FigurePose? = nil, _ out: Double, _ back: Double) -> [Frame] {
            [Frame(pose: a, via: via, seconds: out), Frame(pose: b, via: via, seconds: back)]
        }
        let stand = Self.stand
        switch self {
        case .squat:
            var tall = stand, low = Self.squatted(lean: 0.62)
            tall.feet = low.feet
            low.hands = .init(0.14, 0.92, 0.54)
            return there(tall, low, 1.5, 1.2)
        case .gobletDumbbell, .gobletKettlebell:
            var tall = stand, low = Self.squatted(lean: 0.45)
            tall.feet = low.feet
            tall.hands = .init(0.045, 1.21, 0.25)
            low.hands = .init(0.045, 0.80, 0.26)
            tall.elbows = [0.45, -1, 0]
            low.elbows = tall.elbows
            return there(tall, low, 1.6, 1.3)
        case .pushUp:
            var low = Self.prone(shoulder: 0.21)
            low.elbows = [0.7, 0.5, -0.8]
            var high = Self.prone(shoulder: 0.565)
            high.elbows = [0.7, 0.5, -0.8]
            return there(high, low, 1.3, 1.0)
        case .lunge:
            var tall = stand
            tall.hands = .init(0.16, 1.01, 0.07)
            tall.elbows = [1, 0, -0.5]
            var low = tall
            low.pelvis = [0, 0.53, -0.12]
            low.lean = 0.12
            low.hands = .init(0.16, 0.60, -0.04)
            low.feet = .init([0.11, 0.07, 0.24], [-0.11, 0.165, -0.54])
            low.toes = [0, 1.0]
            low.knees = [0.05, -0.35, 1]
            return there(tall, low, 1.2, 1.0) + there(tall, low.mirrored, 1.2, 1.0)
        case .plank:
            var hold = Self.prone(shoulder: 0.315)
            hold.hands = .init(0.13, 0.045, hold.hands.left.z + 0.24)
            hold.elbows = [0.1, -1, -0.5]
            var breath = hold
            breath.pelvis.y += 0.012
            return there(hold, breath, 1.8, 1.8)
        case .bridge:
            var low = Self.supine, high = low
            high.lean = -2.12
            high.neck = -1.45
            high.pelvis = [0, 0.11 + Self.supineBack * 0.522, -FigureJoints.back + Self.supineBack * 0.853]
            low.knees = [0.1, 1, 0.3]
            high.knees = [0.1, 1, 0.3]
            return there(low, high, 1.1, 1.4)
        case .climber:
            var left = Self.prone(shoulder: 0.565)
            left.feet.left = [0.07, 0.17, -0.10]
            left.toes = [0.7, 1.05]
            left.knees = [0.1, -0.25, 1]
            // One foot is on its way in while the other goes out, and the knees clear the floor.
            var half = left
            half.pelvis.y += 0.05
            half.lean += 0.11
            half.feet = .init(0.07, 0.36, -0.46)
            return there(left, left.mirrored, via: half, 0.55, 0.55)
        case .jack:
            var tall = stand, wide = stand, half = stand
            tall.feet = .init(0.07, 0.07, 0)
            half.pelvis.y = 0.96
            half.feet = .init(0.22, 0.12, 0)
            half.hands = .init(0.72, 1.40, 0.02)
            wide.pelvis.y = 0.895
            wide.feet = .init(0.38, 0.07, 0)
            wide.hands = .init(0.22, 1.885, 0.02)
            tall.elbows = [0.3, 0.2, -1]
            half.elbows = tall.elbows
            wide.elbows = tall.elbows
            return there(tall, wide, via: half, 0.55, 0.55)
        case .birdDog:
            var fours = FigurePose(pelvis: [0, 0.50, -0.12], lean: 1.44, neck: 1.35, hands: .init(0.17, 0.045, 0.35),
                                   feet: .init(0.10, 0.075, -0.53), toes: [2.9, 2.9])
            fours.knees = [0, -1, 0.6]
            fours.elbows = [0.2, 0, -1]
            var reach = fours
            reach.hands.left = [0.19, 0.60, 0.88]
            reach.feet.right = [-0.10, 0.53, -0.995]
            reach.toes = [2.9, 1.75]
            return there(fours, reach, 1.4, 1.4) + there(fours, reach.mirrored, 1.4, 1.4)
        case .hinge:
            var tall = stand, low = stand
            tall.hands = .init(0.17, 0.865, 0.13)
            low.pelvis = [0, 0.84, -0.24]
            low.lean = 1.22
            low.neck = 0.95
            low.hands = .init(0.17, 0.46, 0.16)
            var half = tall
            half.pelvis = [0, 0.915, -0.13]
            half.lean = 0.62
            half.neck = 0.48
            half.hands = .init(0.17, 0.735, 0.13)
            return there(tall, low, via: half, 1.7, 1.2)
        case .row:
            var long = stand
            long.pelvis = [0, 0.80, -0.24]
            long.lean = 1.0
            long.neck = 0.75
            long.hands = .init(0.20, 0.52, 0.17)
            long.elbows = [0.3, 0.25, -1]
            var short = long
            short.hands = .init(0.22, 0.83, -0.03)
            return there(long, short, 1.0, 1.4)
        case .shoulderPress:
            var low = stand, high = stand
            low.hands = .init(0.27, 1.45, 0.10)
            high.hands = .init(0.20, 1.945, 0.03)
            low.elbows = [0.6, -1, 0.25]
            high.elbows = [0.6, -1, 0.25]
            return there(low, high, 1.1, 1.5)
        case .curl:
            var low = stand, half = stand, high = stand
            low.hands = .init(0.22, 0.86, 0.06)
            half.hands = .init(0.22, 1.13, 0.27)
            high.hands = .init(0.22, 1.35, 0.15)
            let elbows: SIMD3<Float> = [0.08, -1, -0.35]
            low.elbows = [0.08, -0.6, -1]
            half.elbows = elbows
            high.elbows = elbows
            return there(low, high, via: half, 1.1, 1.6)
        case .floorPress:
            var low = Self.supine
            low.knees = [0.1, 1, 0.3]
            low.elbows = [1, -0.7, 0.5]
            var high = low
            low.hands = .init(0.37, 0.33, -0.36)
            high.hands = .init(0.20, 0.665, -0.45)
            return there(low, high, 1.0, 1.5)
        case .swing:
            var low = stand, half = stand, high = stand
            low.pelvis = [0, 0.79, -0.25]
            low.lean = 1.08
            low.neck = 0.8
            low.hands = .init(0.04, 0.60, -0.13)
            half.pelvis = [0, 0.86, -0.10]
            half.lean = 0.50
            half.hands = .init(0.04, 0.80, 0.33)
            high.pelvis = [0, 0.945, 0.02]
            high.lean = -0.05
            high.hands = .init(0.04, 1.31, 0.51)
            return there(low, high, via: half, 0.75, 0.85)
        case .deadlift:
            var low = stand, tall = stand
            low.pelvis = [0, 0.57, -0.28]
            low.lean = 1.02
            low.neck = 0.75
            low.hands = .init(0.045, 0.27, 0.09)
            tall.hands = .init(0.045, 0.875, 0.12)
            var half = low
            half.pelvis = [0, 0.80, -0.16]
            half.lean = 0.55
            half.neck = 0.4
            half.hands = .init(0.045, 0.665, 0.13)
            return there(low, tall, via: half, 1.2, 1.5)
        case .kettlebellPress:
            var low = stand
            low.hands = .init([0.23, 1.43, 0.12], [-0.17, 1.01, 0.07])
            low.elbows = [0.6, -0.8, 0.1]
            var high = low
            high.hands.left = [0.20, 1.945, 0.03]
            return there(low, high, 1.1, 1.5)
        case .march:
            var tall = stand
            tall.hands.left.x = 0.30
            var up = tall
            up.feet.left = [0.10, 0.50, 0.24]
            up.toes = [0.35, 0]
            return there(tall, up, 0.55, 0.55) + there(tall, Self.swappedLegs(up), 0.55, 0.55)
        }
    }

    /// One loop of the movement in seconds.
    var period: Double { frames.reduce(0) { $0 + $1.seconds } }

    /// The pose after some seconds, eased in and out of every key pose.
    func pose(at time: Double) -> FigurePose { Self.pose(frames, at: time) }

    static func pose(_ frames: [Frame], at time: Double) -> FigurePose {
        let period = frames.reduce(0) { $0 + $1.seconds }
        var left = time.truncatingRemainder(dividingBy: period)
        if left < 0 { left += period }
        for (index, frame) in frames.enumerated() {
            if left < frame.seconds || index == frames.count - 1 {
                let t = Float(min(max(left / frame.seconds, 0), 1))
                return .between(frame.pose, frames[(index + 1) % frames.count].pose, via: frame.via, t * t * (3 - 2 * t))
            }
            left -= frame.seconds
        }
        return frames[0].pose
    }

    /// The pose that says most about the exercise, for a still picture: the second key pose.
    var still: FigurePose { frames[1].pose }

    // MARK: Starting poses

    private static let stand = FigurePose(pelvis: [0, 0.948, 0], lean: 0.02, hands: .init(0.235, 0.865, 0.05), feet: .init(0.12, 0.07, 0))

    private static func squatted(lean: Float) -> FigurePose {
        FigurePose(pelvis: [0, 0.50, -0.24], lean: lean, neck: lean * 0.5, hands: .init(0.14, 0.88, 0.5), feet: .init(0.17, 0.07, 0),
                   knees: [0.45, 0, 1])
    }

    /// Face down on the toes, straight from the ankles to the shoulders, with the hands under the shoulders of the high pose.
    private static func prone(shoulder height: Float) -> FigurePose {
        let ankle = SIMD3<Float>(0, 0.165, -0.82)
        let legs: Float = 0.885, whole = legs + FigureJoints.back
        let rise = (height - ankle.y) / whole, ahead = (1 - rise * rise).squareRoot()
        let along = SIMD3<Float>(0, rise, ahead)
        var pose = FigurePose(pelvis: ankle + along * legs, lean: atan2(ahead, rise), neck: atan2(ahead, rise) - 0.12,
                              hands: .init(0.23, 0.045, 0.45), feet: .init(0.08, ankle.y, ankle.z), toes: [1.05, 1.05])
        pose.knees = [0, -1, 0.4]
        return pose
    }

    /// On the back with bent knees.
    private static let supine = FigurePose(pelvis: [0, 0.11, 0], lean: -.pi / 2, neck: -.pi / 2, hands: .init(0.27, 0.05, 0.03),
                                           feet: .init(0.12, 0.07, 0.40), elbows: [1, 0, 0])
    private static let supineBack = FigureJoints.back

    private static func swappedLegs(_ pose: FigurePose) -> FigurePose {
        var other = pose
        other.feet = pose.feet.mirrored
        other.toes = [pose.toes.y, pose.toes.x]
        return other
    }
}

// MARK: - Sessions

/// A session: its exercises one after the other, a few times around.
struct HomeSession: Identifiable, Equatable {
    let id: String
    let title: String
    let focus: String
    let gear: TrainingGear
    let exercises: [HomeExercise]
    let rounds: Int
    /// Seconds.
    let work: Int
    let rest: Int

    /// Rounded to whole minutes.
    var minutes: Int { max(Int((Double(steps.reduce(0) { $0 + $1.seconds }) / 60).rounded()), 1) }

    static let all: [HomeSession] = [
        HomeSession(id: "vakna", title: "Vakna", focus: "Hela kroppen", gear: .body,
                    exercises: [.jack, .squat, .pushUp, .bridge, .plank], rounds: 2, work: 30, rest: 15),
        HomeSession(id: "puls", title: "Puls hemma", focus: "Kondition", gear: .body,
                    exercises: [.jack, .climber, .squat, .climber, .lunge], rounds: 3, work: 30, rest: 15),
        HomeSession(id: "mitten", title: "Stark mitt", focus: "Mage och rygg", gear: .body,
                    exercises: [.plank, .birdDog, .climber, .bridge], rounds: 3, work: 40, rest: 20),
        HomeSession(id: "hantlar-hela", title: "Hela kroppen", focus: "Styrka", gear: .dumbbells,
                    exercises: [.gobletDumbbell, .row, .hinge, .shoulderPress], rounds: 3, work: 40, rest: 20),
        HomeSession(id: "hantlar-over", title: "Överkropp", focus: "Bröst, rygg och armar", gear: .dumbbells,
                    exercises: [.floorPress, .row, .shoulderPress, .curl], rounds: 3, work: 40, rest: 20),
        HomeSession(id: "kettlebell-sving", title: "Svingen", focus: "Säte och puls", gear: .kettlebell,
                    exercises: [.deadlift, .swing, .gobletKettlebell, .swing], rounds: 3, work: 30, rest: 30),
        HomeSession(id: "kettlebell-hela", title: "Hela kroppen", focus: "Styrka", gear: .kettlebell,
                    exercises: [.deadlift, .kettlebellPress, .gobletKettlebell, .march], rounds: 3, work: 40, rest: 20)
    ]

    /// Everything that happens, in order: a moment to get ready, then work and rest by turns, ending with work.
    var steps: [SessionStep] {
        var steps = [SessionStep(kind: .ready, exercise: exercises[0], round: 1, seconds: 10)]
        for round in 1...rounds {
            for (index, exercise) in exercises.enumerated() {
                steps.append(SessionStep(kind: .work, exercise: exercise, round: round, seconds: work))
                let isLast = index == exercises.count - 1
                guard !(isLast && round == rounds) else { break }
                steps.append(SessionStep(kind: .rest, exercise: exercises[(index + 1) % exercises.count],
                                         round: isLast ? round + 1 : round, seconds: rest))
            }
        }
        return steps
    }
}

struct SessionStep: Equatable {
    enum Kind { case ready, work, rest }

    let kind: Kind
    /// The one to do, or the one to get ready for.
    let exercise: HomeExercise
    let round: Int
    let seconds: Int
}

/// Where a session is. It counts from the clock on the wall, so a late tick never makes a step longer.
struct SessionClock: Equatable {
    let steps: [SessionStep]
    private(set) var index = 0
    /// When the step under way ends, or how much of it is left while paused.
    private(set) var end: Date?
    private var left: TimeInterval

    init(_ steps: [SessionStep]) {
        self.steps = steps
        left = TimeInterval(steps.first?.seconds ?? 0)
    }

    var isRunning: Bool { end != nil }
    var isDone: Bool { index >= steps.count }
    var step: SessionStep? { steps.indices.contains(index) ? steps[index] : nil }

    /// Seconds left of the step, never under 0.
    func remaining(at now: Date) -> TimeInterval { max(end.map { $0.timeIntervalSince(now) } ?? left, 0) }

    /// How much of the step has gone, 0 to 1.
    func share(at now: Date) -> Double {
        guard let step, step.seconds > 0 else { return 1 }
        return min(max(1 - remaining(at: now) / Double(step.seconds), 0), 1)
    }

    mutating func start(at now: Date) {
        guard end == nil, !isDone else { return }
        end = now.addingTimeInterval(left)
    }

    mutating func pause(at now: Date) {
        guard end != nil else { return }
        left = remaining(at: now)
        end = nil
    }

    /// Moves on past every step that has ended.
    mutating func advance(to now: Date) {
        while let current = end, current <= now, !isDone {
            index += 1
            if let step { end = current.addingTimeInterval(TimeInterval(step.seconds)) } else { finish() }
        }
    }

    /// To the next exercise or the one before, over the rest between.
    mutating func skip(_ way: Int, at now: Date) {
        guard !isDone else { return }
        var target = index + way
        while steps.indices.contains(target), steps[target].kind != .work { target += way }
        if target < 0 { target = 0 }
        index = min(target, steps.count)
        guard let step else { return finish() }
        left = TimeInterval(step.seconds)
        if end != nil { end = now.addingTimeInterval(left) }
    }

    private mutating func finish() {
        index = steps.count
        end = nil
        left = 0
    }
}
