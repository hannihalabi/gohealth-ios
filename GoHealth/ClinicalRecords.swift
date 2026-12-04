import Combine
import CryptoKit
import Foundation
import HealthKit
import SwiftUI

struct ClinicalEnvelope: Decodable { let records: [ClinicalRecord] }
struct ClinicalArchiveAttachment: Decodable, Identifiable {
    let id: UUID
    let size: Int
    let imageCount: Int
}
struct ClinicalRecord: Decodable, Identifiable {
    let id: UUID
    let kind: String
    let version: Int
    let payload: ClinicalPayload
    let published_at: String?
    let correction_reason: String?
    let imageArchive: ClinicalArchiveAttachment?

    enum CodingKeys: String, CodingKey {
        case id, kind, version, payload, published_at, correction_reason
        case imageArchive = "image_archive"
    }
}
struct ClinicalPayload: Decodable {
    let title: String
    let sampledAt: String
    let source: String
    let comment: String
    let observations: [ClinicalObservation]?
    let vaccine: String?
    let dose: String?
    let batch: String?
    let location: String?
    let modality: String?
    let bodyPart: String?
    let conclusion: String?

    var date: Date? { ClinicalDates.parse(sampledAt) }
}
enum ClinicalDates {
    static func parse(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}
struct ClinicalObservation: Decodable, Identifiable {
    let code: String
    let name: String
    let value: String
    let comparator: String
    let unit: String
    let referenceLow: Double?
    let referenceHigh: Double?
    let referenceText: String
    var id: String { code }
    var numericValue: Double? {
        guard comparator == "=", let number = Double(value), number.isFinite else { return nil }
        return number
    }
    var formattedValue: String { "\(comparator == "=" || comparator == "text" ? "" : comparator)\(value) \(unit)" }
    var reference: String {
        if !referenceText.isEmpty { return referenceText }
        if referenceLow == nil && referenceHigh == nil { return "Referensintervall saknas" }
        return "\(referenceLow.map { $0.formatted() } ?? "—") – \(referenceHigh.map { $0.formatted() } ?? "—") \(unit)"
    }
    var outsideReference: Bool {
        guard let number = numericValue else { return false }
        return referenceLow.map { number < $0 } == true || referenceHigh.map { number > $0 } == true
    }
}
struct ClinicalVitalSample: Encodable {
    let source_id: UUID
    let kind: String
    let value: Double?
    let unit: String
    let start_at: String
    let end_at: String
    let source: String
    let definition: String
    let metadata: ClinicalPortalMetadata
}
struct ClinicalPortalMetadata: Encodable {
    let title: String
    let display_unit: String
    let healthkit_type: String
    let source_bundle: String
    let source_version: String?
    let device_id: String?
    let user_entered: Bool
    let sample_class: String
    var observed_at: String? = nil
    var category_value: Int? = nil
    var workout_activity: UInt? = nil
}
struct ClinicalVitalsBatch: Encodable {
    var p_samples: [ClinicalVitalSample] = []
    var p_deleted: [UUID] = []
    var p_display: [ClinicalDisplayValue] = []
    var p_state: String = "syncing"
}

@MainActor
final class ClinicalStore: ObservableObject {
    @Published private(set) var records: [ClinicalRecord] = []
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    @Published private(set) var syncMessage: String?
    @Published private(set) var isSyncing = false
    let accountID: UUID
    private let isBeta: Bool
    private let preferences = UserDefaults.standard
    private let fetch: () async throws -> ClinicalEnvelope
    private let upload: (ClinicalVitalsBatch) async throws -> Void
    let downloadArchive: (ClinicalArchiveAttachment) async throws -> Data
    private let health = HKHealthStore()
    private let backgroundQueue: ClinicalSyncQueue
    private weak var source: HealthStore?
    let healthDataChanged = PassthroughSubject<Void, Never>()
    private var outbox: ClinicalSyncOutbox?
    private var stepCheckpoint: ClinicalStepCheckpoint?
    private var pendingStepHistory: Bool?
    private var retry: Task<Void, Never>?

    init(accountID: UUID, isBeta: Bool, fetch: @escaping () async throws -> ClinicalEnvelope,
         upload: @escaping (ClinicalVitalsBatch) async throws -> Void,
         downloadArchive: @escaping (ClinicalArchiveAttachment) async throws -> Data) {
        self.accountID = accountID; self.isBeta = isBeta; self.fetch = fetch; self.upload = upload
        self.downloadArchive = downloadArchive
        self.backgroundQueue = ClinicalSyncQueue(accountID: accountID)
    }
    deinit { retry?.cancel() }
    var imageRecords: [ClinicalRecord] { records.filter { $0.imageArchive != nil } }
    var hasPendingBackgroundSync: Bool { !backgroundQueue.pending.isEmpty }

    func queueBackgroundSync(_ identifiers: [String]) {
        backgroundQueue.enqueue(identifiers)
    }

    func attach(to source: HealthStore) {
        guard !isBeta, !source.isBeta else { return }
        self.source = source
        source.onMeasurementsChanged = { [weak self] in
            Task { await self?.sync() }
        }
    }
    func refresh() async {
        guard !isBeta, !isLoading else { return }
        isLoading = true; defer { isLoading = false }
        do {
            let result = try await fetch()
            try Task.checkCancellation()
            records = result.records.sorted { ($0.payload.date ?? .distantPast) > ($1.payload.date ?? .distantPast) }
            error = nil
        } catch {
            if !Task.isCancelled { self.error = "Svar kunde inte hämtas. Kontrollera din kontokoppling och försök igen." }
        }
    }

    func syncInBackground(from source: HealthStore, deadline: ContinuousClock.Instant) async -> Bool {
        guard !isBeta, !source.isBeta, HKHealthStore.isHealthDataAvailable(), !isSyncing else { return false }
        let queued = backgroundQueue.pending
        guard !queued.isEmpty else { return true }
        isSyncing = true
        defer { finishSync() }

        let steps = HKQuantityType(.stepCount).identifier
        let sleep = HKCategoryType(.sleepAnalysis).identifier
        let heart = HKQuantityType(.heartRate).identifier
        let spirometry = [HKQuantityType(.forcedExpiratoryVolume1).identifier, HKQuantityType(.forcedVitalCapacity).identifier]
        let priorities = [sleep, steps, heart]
        let types = Dictionary(source.portalSampleTypes.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        let descriptors = Self.descriptors(from: source)
        let recent = Self.recentStepsStart()
        var recentStepsUploaded = false
        if queued[steps] != nil || queued[heart] != nil {
            do {
                try await syncDailySteps(from: source, start: recent, deadline: deadline)
                recentStepsUploaded = true
            } catch is CancellationError {
                return false
            } catch {
                if (error as? HKError)?.code == .errorDatabaseInaccessible { return false }
            }
        }

        let bookkeeping = [ClinicalSyncQueue.completion, ClinicalSyncQueue.stepHistory]
        let remainingTypes = queued.keys.filter { !priorities.contains($0) && !bookkeeping.contains($0) }.sorted()
        for identifier in priorities + remainingTypes {
            guard let generation = queued[identifier] else { continue }
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return false }
            do {
                if let type = types[identifier] {
                    let hasMore = try await syncPage(type: type, descriptors: descriptors) { samples, deleted in
                        if spirometry.contains(identifier) {
                            try await self.syncSpirometry(from: source, deadline: deadline)
                        }
                        try await self.reconcileHistoricalSteps(from: source, type: type, samples: samples, deleted: deleted, before: recent, deadline: deadline)
                    }
                    if hasMore || (!recentStepsUploaded && (identifier == steps || identifier == heart)) { continue }
                }
                try Task.checkCancellation()
                backgroundQueue.acknowledge(identifier, generation: generation)
            } catch is CancellationError {
                return false
            } catch {
                if (error as? HKError)?.code == .errorDatabaseInaccessible { return false }
            }
        }
        guard !Task.isCancelled, ContinuousClock.now < deadline else { return false }
        if let generation = backgroundQueue.pending[ClinicalSyncQueue.stepHistory] {
            do {
                try await syncDailySteps(from: source, deadline: deadline)
                backgroundQueue.acknowledge(ClinicalSyncQueue.stepHistory, generation: generation)
            } catch { return false }
        }
        let pending = backgroundQueue.pending
        if pending.count == 1, let generation = pending[ClinicalSyncQueue.completion] {
            do {
                try await upload(ClinicalVitalsBatch(p_state: "complete"))
                backgroundQueue.acknowledge(ClinicalSyncQueue.completion, generation: generation)
            } catch { return false }
        }
        return !hasPendingBackgroundSync
    }

    func sync(allStepHistory: Bool = true) async {
        guard !isBeta, let source, !source.isBeta, HKHealthStore.isHealthDataAvailable() else { return }
        if isSyncing {
            pendingStepHistory = allStepHistory || pendingStepHistory == true
            return
        }
        retry?.cancel(); retry = nil
        isSyncing = true
        defer { finishSync() }
        var failures: [String] = []
        var includeAllSteps = allStepHistory
        do {
            if outbox == nil { outbox = try ClinicalSyncOutbox(accountID: accountID) }
            repeat {
                includeAllSteps = includeAllSteps || pendingStepHistory == true
                pendingStepHistory = nil
                do {
                    try await syncDailySteps(from: source, start: includeAllSteps ? nil : Self.recentStepsStart())
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    failures.append("steps-daily")
                }
                try enqueueDisplayValues(source)
                try await flushDisplayValues()
                let sleep = HKCategoryType(.sleepAnalysis)
                var pending = source.portalSampleTypes.sorted { ($0 == sleep ? 0 : 1, $0.identifier) < ($1 == sleep ? 0 : 1, $1.identifier) }
                let descriptors = Self.descriptors(from: source)
                while !pending.isEmpty {
                    var remaining: [HKSampleType] = []
                    for type in pending {
                        try Task.checkCancellation()
                        do {
                            let hasMore = try await syncPage(type: type, descriptors: descriptors) { samples, deleted in
                                try await self.reconcileHistoricalSteps(from: source, type: type, samples: samples, deleted: deleted, before: Self.recentStepsStart())
                            }
                            if hasMore { remaining.append(type) }
                        } catch is CancellationError { throw CancellationError() }
                        catch { failures.append(type.identifier) }
                    }
                    pending = remaining
                    try enqueueDisplayValues(source)
                    try await flushDisplayValues()
                }
                if failures.isEmpty { includeAllSteps = false }
            } while pendingStepHistory != nil && failures.isEmpty
            if failures.isEmpty {
                try await upload(ClinicalVitalsBatch(p_state: "complete"))
                syncMessage = "Appens läsbara mätvärden och historik är synkroniserade till vårdteamet."
            } else { throw URLError(.cannotLoadFromNetwork) }
        } catch {
            try? await upload(ClinicalVitalsBatch(p_state: "retrying"))
            syncMessage = "Synkningen är inte klar. Väntande värden sparas och försöks igen automatiskt. " + (failures.isEmpty ? error.localizedDescription : "Kunde inte slutföra \(Set(failures).count) datatyper.")
            if !Task.isCancelled {
                let retryAllSteps = includeAllSteps
                retry = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(60)); guard let self else { return }; self.retry = nil; await self.sync(allStepHistory: retryAllSteps) } catch {}
                }
            }
        }
    }

    private func finishSync() {
        isSyncing = false
        if pendingStepHistory != nil && !Task.isCancelled {
            Task { [weak self] in
                guard let self, let includeAllSteps = self.pendingStepHistory else { return }
                await self.sync(allStepHistory: includeAllSteps)
            }
        }
    }

    private static func descriptors(from source: HealthStore) -> [String: PortalQuantityDefinition] {
        Dictionary(source.portalQuantityDefinitions.map { ($0.type.identifier, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func syncPage(type: HKSampleType, descriptors: [String: PortalQuantityDefinition],
                          beforeAcknowledging: (([HKSample], [HKDeletedObject]) async throws -> Void)? = nil) async throws -> Bool {
        let key = "clinicalAutomaticAnchor.v3.\(accountID).\(type.identifier)"
        let anchor = try preferences.data(forKey: key).flatMap { try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
        let (samples, deleted, next) = try await readPage(type: type, anchor: anchor)
        try Task.checkCancellation()
        if !samples.isEmpty || !deleted.isEmpty {
            let descriptor = descriptors[type.identifier]
            let fallbackUnits: [HKQuantityType: HKUnit]
            if !samples.isEmpty, let quantity = type as? HKQuantityType, descriptor == nil {
                fallbackUnits = try await health.preferredUnits(for: [quantity])
            } else { fallbackUnits = [:] }
            let values = try samples.map { try Self.convert($0, descriptor: descriptor, fallbackUnits: fallbackUnits) }
            try await beforeAcknowledging?(samples, deleted)
            try Task.checkCancellation()
            try await upload(ClinicalVitalsBatch(p_samples: values, p_deleted: deleted.map(\.uuid)))
        }
        if let next {
            preferences.set(try NSKeyedArchiver.archivedData(withRootObject: next, requiringSecureCoding: true), forKey: key)
        }
        if !samples.isEmpty || !deleted.isEmpty {
            // Stay below the shared account upload limit.
            try await Task.sleep(for: .milliseconds(800))
        }
        return samples.count + deleted.count >= 500
    }

    private static var portalCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        return calendar
    }

    private static func recentStepsStart() -> Date {
        let calendar = portalCalendar
        return calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: Date()))!
    }

    private func reconcileHistoricalSteps(from source: HealthStore, type: HKSampleType, samples: [HKSample],
                                          deleted: [HKDeletedObject], before recent: Date, deadline: ContinuousClock.Instant? = nil) async throws {
        let isSteps = type == HKQuantityType(.stepCount)
        guard isSteps || type == HKQuantityType(.heartRate) else { return }
        // A deletion carries its ID without a date. Reconcile history after uploading the new measurements.
        if isSteps && !deleted.isEmpty {
            backgroundQueue.enqueue([ClinicalSyncQueue.stepHistory])
        }
        let oldSteps = samples.filter {
            $0.startDate < recent && (isSteps || $0.sourceRevision.source.bundleIdentifier.hasPrefix("com.garmin.connect"))
        }
        let calendar = Self.portalCalendar
        guard let first = oldSteps.map(\.startDate).min(), let last = oldSteps.map(\.endDate).max(),
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else { return }
        try await syncDailySteps(from: source, start: calendar.startOfDay(for: first), through: min(end, recent), deadline: deadline)
    }

    private func syncDailySteps(from source: HealthStore, start: Date? = nil, through end: Date? = nil,
                               deadline: ContinuousClock.Instant? = nil) async throws {
        let checkpoint = try stepCheckpoint ?? ClinicalStepCheckpoint(accountID: accountID)
        stepCheckpoint = checkpoint
        let calendar = Self.portalCalendar
        let observedAt = Date()
        let days = try await source.portalStepHistory(start: start, end: end ?? observedAt, calendar: calendar)
        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let metadata = ClinicalPortalMetadata(
            title: "Steg per dag", display_unit: "steg", healthkit_type: HKQuantityType(.stepCount).identifier,
            source_bundle: "com.apple.HealthKit", source_version: nil, device_id: nil, user_entered: false,
            sample_class: "HKStatisticsCollection", observed_at: timestamp.string(from: observedAt)
        )
        let changes = days.compactMap { day -> (String, Double, ClinicalVitalSample)? in
            let total = day.count.rounded()
            let date = dayFormatter.string(from: day.date)
            guard end.map({ day.date < $0 }) ?? true,
                  (0..<1_000_000).contains(total), !checkpoint.contains(day: date, total: total),
                  let nextDay = calendar.date(byAdding: .day, value: 1, to: day.date) else { return nil }
            // Keep the endpoint inside the Swedish date used by the portal's daily rollup.
            let end = min(observedAt, nextDay.addingTimeInterval(-1))
            guard end > day.date else { return nil }
            return (date, total, ClinicalVitalSample(
                source_id: Self.stepDayID(date), kind: "steps", value: total, unit: "count",
                start_at: timestamp.string(from: day.date), end_at: timestamp.string(from: end),
                source: "Apple Hälsa", definition: "steps-daily", metadata: metadata
            ))
        }

        for start in stride(from: 0, to: changes.count, by: 100) {
            let page = changes[start..<min(start + 100, changes.count)]
            try Task.checkCancellation()
            if let deadline, ContinuousClock.now >= deadline { throw CancellationError() }
            try await upload(ClinicalVitalsBatch(p_samples: page.map { $0.2 }))
            try checkpoint.acknowledge(page.map { ($0.0, $0.1) })
            try await Task.sleep(for: .milliseconds(800))
        }
    }

    // The ID matches previously shared steps and stays the same if HealthKit corrects the day.
    nonisolated private static func stepDayID(_ day: String) -> UUID {
        let key = "gohealth.steps-daily.\(day)"
        var bytes = Array(SHA256.hash(data: Data(key.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    private func enqueueDisplayValues(_ source: HealthStore) throws {
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; let now = formatter.string(from: Date())
        var values = source.readings.map { reading in
            ClinicalDisplayValue(event_id: UUID(), key: reading.id, display_kind: "current", title: reading.title,
                section: reading.section, value: reading.value, unit: reading.unit, source: reading.detail,
                measured_at: nil, observed_at: now)
        }
        // Raw quantities already have full HealthKit history. Derived/app-only
        // histories are discovered from the same dictionary used by the UI.
        let rawIDs = Set(source.portalQuantityDefinitions.map(\.id))
        for (key, entries) in source.metricHistory where !rawIDs.contains(key) {
            let reading = source.readings.first { $0.id == key }
            values += entries.map { entry in
                ClinicalDisplayValue(event_id: UUID(), key: key, display_kind: "history", title: reading?.title ?? key,
                    section: reading?.section ?? "Appvärden", value: entry.value, unit: reading?.unit ?? "",
                    source: entry.detail, measured_at: formatter.string(from: entry.date), observed_at: now, record_id: entry.id)
            }
        }
        try outbox?.enqueue(values)
    }

    private func syncSpirometry(from source: HealthStore, deadline: ContinuousClock.Instant) async throws {
        let entries = try await source.portalSpirometryHistory()
        if outbox == nil { outbox = try ClinicalSyncOutbox(accountID: accountID) }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let now = formatter.string(from: Date())
        var values = entries.map {
            ClinicalDisplayValue(event_id: UUID(), key: "fev1-fvc", display_kind: "history", title: "FEV₁/FVC",
                section: "Lungfunktion", value: $0.value, unit: "%", source: $0.detail,
                measured_at: formatter.string(from: $0.date), observed_at: now, record_id: $0.id)
        }
        let latest = entries.first
        values.append(ClinicalDisplayValue(event_id: UUID(), key: "fev1-fvc", display_kind: "current", title: "FEV₁/FVC",
            section: "Lungfunktion", value: latest?.value ?? "—", unit: "%",
            source: latest.map { "\($0.detail) · \($0.date.formatted(date: .abbreviated, time: .shortened)) · Visa historik" } ??
                "Kräver matchande FEV₁ och FVC · Visa historik", measured_at: nil, observed_at: now))
        try outbox?.enqueue(values)
        try await flushDisplayValues(deadline: deadline)
    }

    private func flushDisplayValues(deadline: ContinuousClock.Instant? = nil) async throws {
        while let page = outbox?.page(), !page.isEmpty {
            try Task.checkCancellation()
            if let deadline, ContinuousClock.now >= deadline { throw CancellationError() }
            try await upload(ClinicalVitalsBatch(p_display: page))
            try outbox?.acknowledge(page)
            try await Task.sleep(for: .milliseconds(800))
        }
    }
    private func readPage(type: HKSampleType, anchor: HKQueryAnchor?) async throws -> ([HKSample], [HKDeletedObject], HKQueryAnchor?) {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKAnchoredObjectQuery(type: type, predicate: nil, anchor: anchor, limit: 500) { _, samples, deleted, next, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: (samples ?? [], deleted ?? [], next)) }
            }
            health.execute(query)
        }
    }
    private static func convert(_ sample: HKSample, descriptor: PortalQuantityDefinition?, fallbackUnits: [HKQuantityType: HKUnit]) throws -> ClinicalVitalSample {
        var kind: String; let value: Double?; let unit: String; let definition: String
        var title = descriptor?.title ?? sample.sampleType.identifier
        var metadata = ClinicalPortalMetadata(title: title, display_unit: descriptor?.unitLabel ?? "",
            healthkit_type: sample.sampleType.identifier, source_bundle: sample.sourceRevision.source.bundleIdentifier,
            source_version: sample.sourceRevision.version, device_id: sample.device?.localIdentifier,
            user_entered: sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool ?? false, sample_class: String(describing: type(of: sample)))
        if let quantity = sample as? HKQuantitySample {
            guard let hkUnit = descriptor?.unit ?? fallbackUnits[quantity.quantityType] else { throw URLError(.cannotDecodeContentData) }
            var number = quantity.quantity.doubleValue(for: hkUnit)
            if hkUnit == .percent() { number *= 100 }
            guard number.isFinite else { throw URLError(.cannotDecodeContentData) }
            kind = descriptor.map { ($0.cumulative ? "raw." : "") + $0.id } ?? quantity.quantityType.identifier
            unit = descriptor?.unitLabel ?? hkUnit.unitString
            if descriptor?.cumulative == true { title += " – råmätningar" }
            value = number; definition = kind
        } else if let category = sample as? HKCategorySample {
            metadata.category_value = category.value
            if category.categoryType == HKCategoryType(.sleepAnalysis) {
                let stages = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue: "asleep-unspecified", HKCategoryValueSleepAnalysis.asleepCore.rawValue: "asleep-core", HKCategoryValueSleepAnalysis.asleepDeep.rawValue: "asleep-deep", HKCategoryValueSleepAnalysis.asleepREM.rawValue: "asleep-rem"]
                if let stage = stages[category.value] { kind = "sleep"; title = "Registrerad sömn"; value = nil; unit = "interval"; definition = stage }
                else if category.value == HKCategoryValueSleepAnalysis.awake.rawValue || category.value == HKCategoryValueSleepAnalysis.inBed.rawValue {
                    kind = category.value == HKCategoryValueSleepAnalysis.awake.rawValue ? "sleep-awake" : "sleep-in-bed"; title = kind == "sleep-awake" ? "Vaken under sömnregistrering" : "Tid i säng"; value = nil; unit = "interval"; definition = kind
                } else { kind = "sleep-other"; title = "Sömn – övrig registrering"; value = Double(category.value); unit = "category"; definition = kind }
            } else { kind = category.categoryType.identifier; value = Double(category.value); unit = "category"; definition = kind }
        } else if let workout = sample as? HKWorkout {
            kind = "workout"; title = "Träningspass"; value = workout.duration / 60; unit = "min"; definition = kind
            metadata.workout_activity = workout.workoutActivityType.rawValue
        } else { throw URLError(.cannotDecodeContentData) }
        metadata = ClinicalPortalMetadata(title: title, display_unit: unit == "interval" ? "" : unit,
            healthkit_type: metadata.healthkit_type, source_bundle: metadata.source_bundle,
            source_version: metadata.source_version, device_id: metadata.device_id,
            user_entered: metadata.user_entered, sample_class: metadata.sample_class,
            category_value: metadata.category_value, workout_activity: metadata.workout_activity)
        let formatter = ISO8601DateFormatter()
        return ClinicalVitalSample(source_id: sample.uuid, kind: kind, value: value, unit: unit,
            start_at: formatter.string(from: sample.startDate), end_at: formatter.string(from: sample.endDate),
            source: "\(sample.sourceRevision.source.name) · \(sample.sourceRevision.source.bundleIdentifier)", definition: definition, metadata: metadata)
    }
}

struct ClinicalRecordsView: View {
    @ObservedObject var store: ClinicalStore
    var body: some View {
        List {
            Section("Automatisk synkning till vårdteamet") {
                Text("Alla appens läsbara mätvärden och hela den tillgängliga historiken delas automatiskt. Nya mätvärden följer med utan separata val.")
                if let message = store.syncMessage { Text(message).font(.caption) }
                Button(store.isSyncing ? "Synkroniserar…" : "Försök synkronisera nu") { Task { await store.sync() } }.disabled(store.isSyncing)
            }
            if let error = store.error { Section { Text(error).foregroundStyle(.secondary); Button("Försök igen") { Task { await store.refresh() } } } }
            if store.isLoading { ProgressView("Hämtar svar…") }
            if store.records.isEmpty && !store.isLoading { Section { Text("Inga publicerade svar från vårdteamet finns att visa.").foregroundStyle(.secondary) } }
            ForEach(store.records) { record in
                Section {
                    if let date = record.payload.date { Text(date, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary) }
                    Text(record.payload.source).font(.caption)
                    ForEach(record.payload.observations ?? []) { observation in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack { Text(observation.name); Spacer(); Text(observation.formattedValue).fontWeight(.semibold) }
                            Text(observation.reference).font(.caption).foregroundStyle(.secondary)
                            if observation.outsideReference { Text("Utanför laboratoriets referensintervall").font(.caption).foregroundStyle(.orange) }
                        }
                    }
                    if let vaccine = record.payload.vaccine { Text("\(vaccine) · dos \(record.payload.dose ?? "—")"); Text(record.payload.location ?? "").font(.caption) }
                    if let conclusion = record.payload.conclusion { Text("\(record.payload.modality ?? "") · \(record.payload.bodyPart ?? "")").font(.caption); Text(conclusion) }
                    if let archive = record.imageArchive {
                        NavigationLink {
                            PublishedImageArchiveView(record: record, archive: archive, download: store.downloadArchive)
                        } label: {
                            Label("Visa bilder (\(archive.imageCount))", systemImage: "viewfinder")
                        }
                    }
                    if !record.payload.comment.isEmpty { Text(record.payload.comment) }
                    Text("Manuellt registrerat och publicerat av vårdteamet · version \(record.version)").font(.caption2).foregroundStyle(.secondary)
                    if let reason = record.correction_reason { Text("Rättat: \(reason)").font(.caption) }
                } header: { Text(record.payload.title) }
            }
        }
        .navigationTitle("Svar från vårdteamet")
        .task { await store.refresh() }
        .refreshable { await store.refresh() }

    }
}
