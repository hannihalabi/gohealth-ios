import Foundation
import simd

/**
 What Återhämtning's brain shows. Three values for sleep, as averages for the year so far, and two for the body, as
 averages of the last seven days against the person's own normal: all measured by the watch. BDNF is not measured: its
 arrow rises when today's HPₘ, the minutes with a high pulse, are reached. Foundation and simd only, so the tests can
 check the numbers and the geometry with swiftc.
 */
enum RecoveryMeasure: Int, CaseIterable, Identifiable, Hashable {
    case deep, sleep, rem, bdnf, restingPulse, hrv, calm

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .deep: "Djupsömn"
        case .sleep: "Sömn i snitt"
        case .rem: "REMavg"
        case .bdnf: "BDNF"
        case .restingPulse: "Nattpuls"
        case .hrv: "HRV"
        case .calm: "LPₘ"
        }
    }

    /// What VoiceOver says.
    var spoken: String {
        switch self {
        case .rem: "REM-sömn i snitt"
        case .calm: "Minuter med låg puls"
        case .restingPulse: "Vilopuls på natten"
        default: title
        }
    }

    var isSleep: Bool { self == .deep || self == .sleep || self == .rem }

    /// What it is and where it belongs, shown when its label is chosen.
    var text: String {
        switch self {
        case .deep: "Djupsömn syns som långsamma vågor över hjärnbarken. Kroppen repareras, mest under nattens första timmar."
        case .sleep: "Hypotalamus växlar mellan sömn och vakenhet. Vuxna behöver minst sju timmar per natt."
        case .rem: "REM styrs från hjärnstammen. Då drömmer du och hjärnan bearbetar känslor och minnen."
        case .bdnf: "BDNF är ett protein som hjälper hjärnan att bilda och stärka kopplingar, mest i hippocampus. Hög puls får kroppen att bilda mer. Pilen stiger när dagens HPₘ är nått. BDNF mäts inte av klockan."
        case .restingPulse: "Snittpulsen medan du sover. Hjärnstammen bromsar hjärtat på natten. Högre än ditt normala kan bero på sen mat, alkohol, stress eller en infektion på väg."
        case .hrv: "Vagusnerven är kroppens broms. HRV under ditt normala tyder på att kroppen inte har återhämtat sig helt."
        case .calm: "Vagusnerven är kroppens broms. LPₘ är minuterna per dag med puls mellan 40 och 70."
        }
    }

    /// The measures with a label: LPₘ takes HRV's place when the watch does not write HRV to Apple Hälsa.
    static func shown(_ values: [RecoveryMeasure: RecoveryValue]) -> [RecoveryMeasure] {
        [.deep, .sleep, .rem, .bdnf, .restingPulse, values[.hrv] == nil && values[.calm] != nil ? .calm : .hrv]
    }

    // MARK: In the picture

    /// The place in the picture: HRV and LPₘ share the vagus nerve.
    var place: RecoveryMeasure { self == .calm ? .hrv : self }

    /// How far down the picture its label sits: sleep on the left, the body on the right under the gauge, each in the
    /// order of the parts they point at, so no lines cross.
    var height: Double {
        switch self {
        case .deep: 0.15
        case .sleep: 0.42
        case .rem: 0.69
        case .bdnf: 0.46
        case .restingPulse: 0.66
        case .hrv, .calm: 0.86
        }
    }

    /// Where its label may point, in the model: one per side for the paired parts.
    var anchors: [SIMD3<Float>] {
        switch self {
        case .deep: [[0.34, 0.66, 0.34], [-0.34, 0.66, 0.34]]
        case .sleep: [SleepModel.hypothalamus.center]
        case .rem: [SleepModel.pons.center]
        case .bdnf: RecoveryModel.hippocampi.map(\.center)
        case .restingPulse: [RecoveryModel.pulse.center]
        case .hrv, .calm: [[0.13, -0.95, -0.06], [-0.13, -0.95, -0.06]]
        }
    }

    /// How the picture is seen while its label is chosen: the part in the middle and closer.
    var pose: HologramPose {
        switch self {
        case .deep: HologramPose(yaw: 0.45, center: [0, 0.40, 0.05], zoom: 1.4)
        case .bdnf: HologramPose(yaw: 0.45, center: [0, RecoveryModel.hippocampi[0].center.y, 0], zoom: 1.6)
        case .hrv, .calm: HologramPose(yaw: 0.45, center: [0, -0.85, -0.04], zoom: 1.45)
        default: HologramPose(yaw: 0.45, center: anchors[0], zoom: 1.7)
        }
    }

    // MARK: In words

    /// "7 t 12 min", "52 ms", "57 slag/min" or "540 min"; for BDNF today's HPₘ, "4 av 10 HPₘ".
    func format(_ value: Double) -> String {
        switch self {
        case .deep, .sleep, .rem: SleepNights.duration(value)
        case .bdnf: "\(Int(value)) av \(Int(PulseZones.goal)) HPₘ"
        case .restingPulse: "\(Int(value.rounded())) slag/min"
        case .hrv: "\(Int(value.rounded())) ms"
        case .calm: "\(Int(value.rounded())) min"
        }
    }

    /// What a value is judged against, in a few words.
    func goal(_ value: RecoveryValue) -> String {
        switch self {
        case .deep: "Bra: 16–20 % av sömnen, du har \(Int(((value.share ?? 0) * 100).rounded())) %"
        case .sleep: "Bra: minst 7 t"
        case .rem: "Bra: från 1 t 30 min · mål 2 t"
        case .calm: "Mål: \(Int(CalmPulse.goalMinutes)) min"
        case .bdnf: value.state == .good ? "Dagens HPₘ är nått" : "Stiger vid \(Int(PulseZones.goal)) minuter med puls över \(Int(PulseZones.threshold))"
        case .restingPulse, .hrv:
            value.normal.map { "Ditt normala: \(format($0))" } ?? "Jämförs med ditt normala efter några dagar till"
        }
    }

    /// Beside its name in the picture: the value with an arrow when it is off, and for BDNF the arrow alone once it rises.
    func status(_ value: RecoveryValue) -> String {
        self == .bdnf ? (value.state == .good ? "↑ stiger" : "→ \(format(value.value))") : format(value.value) + value.arrow
    }

    /// What the value is made of: "312 nätter i år" or "7 dagar".
    func basis(_ value: RecoveryValue) -> String {
        self == .bdnf ? "idag" : isSleep ? "\(value.count) \(value.count == 1 ? "natt" : "nätter") i år" : "snitt \(value.count) \(value.count == 1 ? "dag" : "dagar")"
    }
}

/// One of the measures, with what it is compared with.
struct RecoveryValue: Equatable {
    enum State: Equatable {
        /// As it should be, or as is normal for the person.
        case good
        /// Under or over it, on the side that says less recovered.
        case low, high
        /// Measured, but without a normal to compare with yet.
        case unknown
    }

    /// Seconds for sleep, otherwise in the measure's own unit.
    let value: Double
    let state: State
    /// How many nights or days it is the average of.
    let count: Int
    /// The person's own normal, for the body's measures.
    var normal: Double? = nil
    /// The last seven nights' average, for sleep.
    var week: Double? = nil
    /// The share of the time asleep, for deep sleep.
    var share: Double? = nil

    /// An arrow beside a value that is off, so the colour is not alone in saying it.
    var arrow: String {
        switch state {
        case .low: " ↓"
        case .high: " ↑"
        case .good, .unknown: ""
        }
    }
}

enum RecoveryValues {
    /// How many days the body's averages cover, and how many before them make the normal.
    static let recent = 7, before = 30
    /// The National Sleep Foundation's panel counts 16–20 % deep sleep as good sleep for adults (Ohayon 2017).
    static let deepShare = 0.16

    /// Time asleep, REM and deep sleep as averages of the year's nights. REM and deep sleep come from the nights with
    /// sleep stages alone.
    static func sleep(_ nights: [SleepNight], now: Date, calendar: Calendar) -> [RecoveryMeasure: RecoveryValue] {
        let year = calendar.component(.year, from: now)
        let slept = nights.filter { $0.asleep > 0 && calendar.component(.year, from: $0.wakeDay) == year }
        let start = calendar.date(byAdding: .day, value: 1 - recent, to: calendar.startOfDay(for: now)) ?? now
        func week(_ nights: [SleepNight], _ seconds: (SleepNight) -> TimeInterval) -> Double? {
            mean(nights.filter { $0.wakeDay >= start }.map(seconds))
        }
        // To the minute, as it is shown: 1 t 30 min is 1 t 30 min.
        func state(_ seconds: Double, _ least: Double) -> RecoveryValue.State {
            (seconds / 60).rounded() >= (least / 60).rounded() ? .good : .low
        }

        var values: [RecoveryMeasure: RecoveryValue] = [:]
        if let asleep = mean(slept.map(\.asleep)) {
            values[.sleep] = RecoveryValue(value: asleep, state: state(asleep, SleepScore.asleepGoal), count: slept.count,
                                           week: week(slept, \.asleep))
        }
        let staged = slept.filter(\.hasStages)
        if let rem = SleepScore.remAverage(staged) {
            values[.rem] = RecoveryValue(value: rem.seconds, state: state(rem.seconds, RemSleep.least), count: rem.count,
                                         week: week(staged) { $0.duration(.rem) })
        }
        if let deep = mean(staged.map { $0.duration(.deep) }), let share = mean(staged.map { $0.duration(.deep) / $0.asleep }) {
            values[.deep] = RecoveryValue(value: deep, state: (share * 100).rounded() >= deepShare * 100 ? .good : .low,
                                          count: staged.count, week: week(staged) { $0.duration(.deep) }, share: share)
        }
        return values
    }

    /// A measure of the body: the average of the last seven days against the average of up to 30 days before them. nil
    /// without a measurement in the last seven days. HRV is off when it is under the normal and the resting pulse when it
    /// is over it, by more than half a standard deviation (the smallest worthwhile change in HRV-guided training), and for
    /// the pulse by at least two beats as well, so a very even person is not warned about nothing.
    static func body(_ measure: RecoveryMeasure, _ days: [Date: Double], now: Date, calendar: Calendar) -> RecoveryValue? {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        let latest = days.filter { $0.key >= day(1 - recent) && $0.key <= today }.map(\.value)
        guard let value = mean(latest) else { return nil }
        let prior = days.filter { $0.key >= day(1 - recent - before) && $0.key < day(1 - recent) }.map(\.value)
        // A few days alone say little about either.
        guard latest.count >= 3, prior.count >= 4, let normal = mean(prior) else {
            return RecoveryValue(value: value, state: .unknown, count: latest.count)
        }
        let variance = prior.reduce(0) { $0 + ($1 - normal) * ($1 - normal) } / Double(prior.count - 1)
        let spread = variance.squareRoot() / 2
        let state: RecoveryValue.State = measure == .hrv
            ? (value < normal - spread ? .low : .good)
            : (value > normal + max(spread, 2) ? .high : .good)
        return RecoveryValue(value: value, state: state, count: latest.count, normal: normal)
    }

    /// LPₘ for the last seven whole days, from the hours with a calm pulse; the day that is under way is left out.
    static func calm(_ hours: [Date: Double], now: Date, calendar: Calendar) -> RecoveryValue? {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -recent, to: today) ?? today
        let days = hours.filter { $0.key >= start && $0.key < today }.map { $0.value * 60 }
        guard let minutes = mean(days) else { return nil }
        return RecoveryValue(value: minutes, state: minutes.rounded() >= CalmPulse.goalMinutes ? .good : .low, count: days.count)
    }

    /// BDNF rises when today's HPₘ are reached. Under the goal it is neither good nor off: nothing is measured, and the day
    /// is not over. nil without a pulse today.
    static func bdnf(pulseMinutes: Double?) -> RecoveryValue? {
        pulseMinutes.map { RecoveryValue(value: $0, state: $0 >= PulseZones.goal ? .good : .unknown, count: 1) }
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

/**
 The head on Återhämtning as points: Grounding's from `BrainModel`, without its amygdalae and insulae, and in their place
 the parts behind the measures, where Sömn has them: the hypothalamus and the pons, below it the centre that keeps the
 heart going, and the two hippocampi, where BDNF does most. Built once.
 */
struct RecoveryModel {
    struct Point {
        var position: SIMD3<Float>
        /// Out of the surface; zero inside a volume.
        var normal: SIMD3<Float>
        /// 0 in a fold, 1 on a ridge; along the nerves, from the brainstem (0) down to the chest (1).
        var shade: Float
        var part: BrainModel.Part
        /// The measure whose colour it takes, or nil.
        var place: RecoveryMeasure?
    }

    /// Behind the amygdalae, along the inside of the temporal lobes.
    static let hippocampi = [Ellipsoid(center: [0.30, -0.03, -0.08], radii: [0.07, 0.07, 0.19]),
                             Ellipsoid(center: [-0.30, -0.03, -0.08], radii: [0.07, 0.07, 0.19])]
    static let pulse = Ellipsoid(center: [0, -0.66, -0.17], radii: [0.11, 0.08, 0.11])

    static let shared = RecoveryModel()

    let points: [Point]

    init() {
        var random = SplitMix(seed: 0x7265_7374)
        var points: [Point] = BrainModel.shared.points.compactMap { point in
            guard point.part != .core else { return nil }
            let place: RecoveryMeasure? = point.part == .cortex ? .deep : point.part == .nerve ? .hrv : nil
            return Point(position: point.position, normal: point.normal, shade: point.shade, part: point.part, place: place)
        }
        for (shape, place, count) in [(SleepModel.hypothalamus, RecoveryMeasure.sleep, 110), (SleepModel.pons, .rem, 190),
                                      (Self.hippocampi[0], .bdnf, 110), (Self.hippocampi[1], .bdnf, 110), (Self.pulse, .restingPulse, 110)] {
            for _ in 0..<count {
                var unit: SIMD3<Float>
                repeat {
                    unit = [random.next(-1, 1), random.next(-1, 1), random.next(-1, 1)]
                } while simd_length_squared(unit) > 1
                points.append(Point(position: shape.center + unit * shape.radii, normal: .zero,
                                    shade: 1 - simd_length(unit) * 0.5, part: .core, place: place))
            }
        }
        self.points = points
    }
}
