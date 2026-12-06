import Foundation
import HealthKit

/**
 The glucose sensor's readings, read from Apple Hälsa: the sensor on the left shoulder measures all the time and its
 app writes the values to Apple Hälsa. Kept apart from HealthStore on purpose: the readings stay on this iPhone and are
 not part of what is synchronised with the care team. The test profile gets example readings.
 */
@MainActor
final class GlucoseStore: ObservableObject {
    enum Status: Equatable {
        /// Not yet known whether GoHealth has asked for access.
        case unknown
        /// Never asked: the page offers to connect.
        case needsAccess
        case loading
        case ready
        case failed(String)
    }

    @Published private(set) var readings: [GlucoseReading] = []
    @Published private(set) var status = Status.unknown
    /// The app that wrote the latest reading, as Apple Hälsa names it.
    @Published private(set) var sourceName: String?
    @Published private(set) var updated: Date?

    let isBeta: Bool
    private let store = HKHealthStore()
    private let type = HKQuantityType(.bloodGlucose)
    private var observer: HKObserverQuery?
    private static let unit = HKUnit.moleUnit(with: .milli, molarMass: HKUnitMolarMassBloodGlucose).unitDivided(by: .liter())
    /// Four weeks, so this week and the last two can be compared.
    private static let days = 28

    init(isBeta: Bool, meals: [Meal] = [], now: Date = .now) {
        self.isBeta = isBeta
        if isBeta {
            readings = GlucoseSamples.readings(now: now, meals: meals)
            sourceName = "Testsensor"
            updated = readings.last?.date
            status = .ready
        }
    }

    var log: GlucoseLog { GlucoseLog(readings: readings) }

    /// Reads at once if access was asked for before; otherwise waits for the patient to connect.
    func prepare() async {
        guard !isBeta else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            status = .failed("Apple Hälsa finns inte på den här enheten.")
            return
        }
        let requestStatus: HKAuthorizationRequestStatus? = await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: [], read: [type]) { status, error in
                continuation.resume(returning: error == nil ? status : nil)
            }
        }
        if requestStatus == .unnecessary {
            await load()
        } else if readings.isEmpty {
            status = .needsAccess
        }
    }

    /// Asks for access to blood glucose only, then reads.
    func connect() async {
        guard !isBeta else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: [type])
            await load()
        } catch {
            status = .failed("Apple Hälsa kunde inte anslutas: \(error.localizedDescription)")
        }
    }

    func load() async {
        guard !isBeta else { return }
        if readings.isEmpty { status = .loading }
        let start = Calendar.current.date(byAdding: .day, value: -Self.days, to: .now)
        let samples: [HKQuantitySample]
        do {
            samples = try await withCheckedThrowingContinuation { continuation in
                let query = HKSampleQuery(sampleType: type,
                                          predicate: HKQuery.predicateForSamples(withStart: start, end: nil),
                                          limit: HKObjectQueryNoLimit,
                                          sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, samples, error in
                    if let error = error as? HKError, error.code == .errorNoData {
                        continuation.resume(returning: [])
                    } else if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: samples as? [HKQuantitySample] ?? [])
                    }
                }
                store.execute(query)
            }
        } catch {
            status = .failed("Blodsockret kunde inte läsas: \(error.localizedDescription)")
            return
        }
        readings = Self.thinned(samples.map { GlucoseReading(date: $0.startDate, mmol: $0.quantity.doubleValue(for: Self.unit)) })
        sourceName = samples.last?.sourceRevision.source.name
        updated = .now
        status = .ready
    }

    /// Sensors that write every minute are kept at one reading per five minutes: the same curve, a lighter page.
    private static func thinned(_ readings: [GlucoseReading]) -> [GlucoseReading] {
        let step: TimeInterval = 5 * 60
        let buckets = Dictionary(grouping: readings) { floor($0.date.timeIntervalSince1970 / step) }
        return buckets.keys.sorted().compactMap { key in
            guard let group = buckets[key], let first = group.first else { return nil }
            return GlucoseReading(date: first.date, mmol: group.map(\.mmol).reduce(0, +) / Double(group.count))
        }
    }

    /// While the page is open, new readings from the sensor's app show without pulling to refresh.
    func startObserving() {
        guard !isBeta, observer == nil, status == .ready else { return }
        let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
            if error == nil { Task { @MainActor in await self?.load() } }
            completion()
        }
        observer = query
        store.execute(query)
    }

    func stopObserving() {
        if let observer { store.stop(observer) }
        observer = nil
    }
}
