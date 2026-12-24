import CoreLocation
import CoreMotion
import MapKit
import SwiftUI

/**
 Where one has been, for Distans. Off until the person turns it on there. The GPS runs only while one moves: after a few
 minutes in the same place it rests, and leaving wakes it again, also with the app closed when location is allowed always.
 A finished trip is kept as a thinned line and its positions are thrown away.

 Everything stays in this iPhone: one folder per account in Application Support, encrypted until the first unlock, left
 out of backups, and gone with the account. Nothing is sent to GoHealth. The map comes from Apple Maps, which is also asked
 whether there is a stop for buses or trains where a vehicle stood still on the way; never where a trip began or ended.
 */
@MainActor
final class RouteStore: NSObject, ObservableObject {
    static let shared = RouteStore()

    enum Access { case unasked, denied, vague, whileOpen, always }

    /// The trips by the day they began, today's unfinished ones among them.
    @Published private(set) var days: [Date: [Trip]] = [:]
    @Published private(set) var isOn = false
    @Published private(set) var access = Access.unasked
    /// Counts the changes of `days`.
    private(set) var version = 0
    /// The latest position.
    @Published private(set) var here: Place?

    private var saved: [Date: [Trip]] = [:]
    private var live: [Trip] = []
    private var isDemo = false
    private var account: UUID?
    private var manager: CLLocationManager?
    private let sensor = CMMotionActivityManager()
    private var positions: [RoutePoint] = []
    private var isMoving = false
    private var wokeAt = Date.distantPast
    private var wantsAlways = false
    /// Where and when one last had moved for real.
    private var anchor: RoutePoint?
    private var watch: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var isShown = false
    private var latestReading = Date.distantPast
    private var stops: [String: Bool] = [:]
    /// The person's word on a trip that is not finished.
    private var words: [(start: Date, mode: TravelMode)] = []

    private static let pointer = "routes.account"
    private static let restAfter: TimeInterval = 300
    private static func switchKey(_ account: UUID) -> String { "routes.on.\(account.uuidString)" }
    private var calendar: Calendar { .current }

    // MARK: Account

    /// When the app starts, also in the background because one has moved: goes on for the account that turned it on.
    func resume() {
        guard let text = UserDefaults.standard.string(forKey: Self.pointer), let id = UUID(uuidString: text) else { return }
        use(account: id)
    }

    func use(account id: UUID) {
        guard account != id else { return }
        leave()
        isDemo = false
        account = id
        UserDefaults.standard.set(id.uuidString, forKey: Self.pointer)
        isOn = UserDefaults.standard.bool(forKey: Self.switchKey(id))
        load()
        if isOn { begin() } else { checkAccess() }
    }

    /// Signed out: nothing more is recorded, and nothing is shown.
    func leave() {
        rest(for: .good)
        account = nil
        UserDefaults.standard.removeObject(forKey: Self.pointer)
        (saved, live, positions, words) = ([:], [], [], [])
        (isOn, here, anchor) = (false, nil, nil)
        publish()
    }

    /// Everything on this iPhone, when the account is deleted.
    func forget(_ id: UUID) {
        if account == id { leave() }
        UserDefaults.standard.removeObject(forKey: Self.switchKey(id))
        if let folder = Self.folder(id) { try? FileManager.default.removeItem(at: folder) }
    }

    /// Thirty days of test data for the test account.
    func showDemo() {
        #if DEBUG
        guard !isDemo else { return }
        leave()
        isDemo = true
        isOn = true
        access = .always
        let calendar = calendar
        Task {
            let days = await Task.detached { RouteDemo.days(now: .now, calendar: calendar) }.value
            guard isDemo else { return }
            saved = days
            here = days[calendar.startOfDay(for: .now)]?.last?.to
            publish()
        }
        #endif
    }

    // MARK: On and off

    func turnOn() {
        guard let account else { return }
        isOn = true
        UserDefaults.standard.set(true, forKey: Self.switchKey(account))
        wantsAlways = true
        begin()
        askForAlways()
        // The question about motion comes after the ones about location.
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        sensor.queryActivityStarting(from: .now.addingTimeInterval(-60), to: .now, to: .main) { _, _ in }
    }

    /// Asked once, right after the first yes, so that a walk with the phone in the pocket is drawn too.
    private func askForAlways() {
        guard wantsAlways, let manager, manager.authorizationStatus == .authorizedWhenInUse else { return }
        wantsAlways = false
        manager.requestAlwaysAuthorization()
    }

    /// No more positions; the lines so far stay.
    func turnOff() {
        guard let account else { return }
        isOn = false
        UserDefaults.standard.set(false, forKey: Self.switchKey(account))
        rest(for: .good)
        read(finished: true)
    }

    func eraseAll() {
        guard let account else { return }
        reading?.cancel()
        (saved, live, positions, words) = ([:], [], [], [])
        if let folder = Self.folder(account) { try? FileManager.default.removeItem(at: folder) }
        publish()
    }

    /// The page is on screen: a trip that is going on is drawn as it grows.
    func show(_ shown: Bool) {
        isShown = shown
        guard shown, !isDemo else { return }
        checkAccess()
        if isOn {
            wake()
            read(finished: false)
        }
    }

    // MARK: Positions

    private func begin() {
        let manager = manager ?? CLLocationManager()
        if self.manager == nil {
            self.manager = manager
            manager.delegate = self
            manager.activityType = .otherNavigation
            manager.pausesLocationUpdatesAutomatically = false
        }
        checkAccess()
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.allowsBackgroundLocationUpdates = true
            if manager.authorizationStatus == .authorizedAlways {
                manager.startMonitoringSignificantLocationChanges()
                manager.startMonitoringVisits()
            }
            wake()
        default: break
        }
    }

    private func checkAccess() {
        let manager = manager ?? CLLocationManager()
        access = switch manager.authorizationStatus {
        case .notDetermined: .unasked
        case .authorizedAlways, .authorizedWhenInUse:
            manager.accuracyAuthorization == .reducedAccuracy ? .vague : manager.authorizationStatus == .authorizedAlways ? .always : .whileOpen
        default: .denied
        }
    }

    private func wake() {
        guard isOn, let manager, access != .denied, access != .unasked else { return }
        if !isMoving {
            isMoving = true
            wokeAt = .now
            anchor = nil
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            manager.distanceFilter = 10
            for region in manager.monitoredRegions { manager.stopMonitoring(for: region) }
        }
        manager.startUpdatingLocation()
        watch?.cancel()
        // The phone says nothing while it lies still, so someone has to look at the clock.
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled, self.isMoving else { return }
                // Without any position, as deep indoors, it rests too.
                if Date.now.timeIntervalSince(self.anchor?.time ?? self.wokeAt) > Self.restAfter {
                    self.read(finished: true)
                    self.rest(for: .now)
                    return
                }
            }
        }
    }

    private enum Rest { case now, good }

    /// Stops the GPS: until one leaves the place, or for good.
    private func rest(for rest: Rest) {
        watch?.cancel()
        isMoving = false
        guard let manager else { return }
        switch rest {
        case .good:
            manager.stopUpdatingLocation()
            manager.stopMonitoringSignificantLocationChanges()
            manager.stopMonitoringVisits()
            for region in manager.monitoredRegions { manager.stopMonitoring(for: region) }
        case .now where access == .always:
            if let place = positions.last?.place ?? here {
                let region = CLCircularRegion(center: CLLocationCoordinate2D(place), radius: 100, identifier: "rest")
                region.notifyOnEntry = false
                manager.startMonitoring(for: region)
            }
            manager.stopUpdatingLocation()
        case .now:
            // Only what runs already may go on without the app open, so it goes on, but sparingly.
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 60
        }
    }

    private func take(_ locations: [CLLocation]) {
        guard isOn else { return }
        // At rest a position far from there means that one has left, however vague it is; a shiver does not.
        let hasLeft = !isMoving && locations.contains { location in
            anchor.map { $0.place.distance(to: Place(location.coordinate)) > max(120, location.horizontalAccuracy) } ?? true
        }
        defer { if hasLeft { wake() } }
        var lines = ""
        for location in locations where location.horizontalAccuracy > 0 && location.horizontalAccuracy <= 100 {
            let point = RoutePoint(time: location.timestamp, place: Place(location.coordinate), accuracy: location.horizontalAccuracy)
            if let last = positions.last, point.time.timeIntervalSince(last.time) < 1 { continue }
            positions.append(point)
            here = point.place
            lines += String(format: "%.1f %.6f %.6f %.0f\n", point.time.timeIntervalSince1970, point.place.latitude, point.place.longitude, point.accuracy)
            if anchor.map({ $0.place.distance(to: point.place) > Journeys.still.meters }) ?? true { anchor = point }
        }
        guard !lines.isEmpty else { return }
        append(lines)
        if isShown && Date.now.timeIntervalSince(latestReading) > 8 { read(finished: false) }
    }

    // MARK: From positions to trips

    /// Reads the positions so far. Finished, the trips are kept and the positions thrown away.
    private func read(finished: Bool) {
        latestReading = .now
        let before = reading
        guard positions.count > 1 else { return }
        let background = UIApplication.shared.beginBackgroundTask(withName: "Routes")
        reading = Task { [weak self] in
            await before?.value
            defer { UIApplication.shared.endBackgroundTask(background) }
            guard let self, !Task.isCancelled, let account = self.account else { return }
            // Now, and not when asked for: the reading before this one may have finished a trip.
            let points = self.positions
            guard points.count > 1, let first = points.first, let last = points.last else { return }
            let motion = await self.motion(from: first.time, to: last.time)
            let known = self.saved.values.flatMap { $0 }.filter(\.isCorrected).sorted { $0.start < $1.start }
            let found = await Task.detached(priority: .utility) { Journeys.read(points, motion: motion, known: known) }.value
            var trips: [Trip] = []
            for (trip, ride) in found {
                var trip = trip
                if let word = self.words.last(where: { abs($0.start.timeIntervalSince(trip.start)) < 90 }) {
                    (trip.mode, trip.isSure, trip.isCorrected) = (word.mode, true, true)
                } else if let ride, let served = await self.served(ride) {
                    (trip.mode, trip.isSure) = ride.mode(served: served)
                }
                trips.append(trip)
            }
            guard !Task.isCancelled, self.account == account else { return }
            if finished {
                for (day, new) in Dictionary(grouping: trips, by: { self.calendar.startOfDay(for: $0.start) }) {
                    let starts = Set(new.map(\.start))
                    self.saved[day] = ((self.saved[day] ?? []).filter { !starts.contains($0.start) } + new).sorted { $0.start < $1.start }
                    self.save(day)
                }
                // The last position is where the next trip begins; what came in meanwhile stays too.
                self.positions.removeAll { $0.time < last.time }
                self.rewrite()
                (self.live, self.words) = ([], [])
            } else {
                self.live = trips
            }
            self.publish()
        }
    }

    private func publish() {
        var all = saved
        for trip in live { all[calendar.startOfDay(for: trip.start), default: []].append(trip) }
        guard all != days else { return }
        version += 1
        days = all
    }

    private func motion(from start: Date, to end: Date) async -> [MotionSpan] {
        guard CMMotionActivityManager.isActivityAvailable(), CMMotionActivityManager.authorizationStatus() == .authorized else { return [] }
        return await withCheckedContinuation { done in
            // From a while before, for what was going on when the trip began.
            sensor.queryActivityStarting(from: start.addingTimeInterval(-600), to: end, to: .main) { found, _ in
                let found = (found ?? []).filter { $0.confidence != .low }
                var spans: [MotionSpan] = []
                for (index, activity) in found.enumerated() {
                    let kind: MotionSpan.Kind? = activity.automotive ? .vehicle : activity.cycling ? .bicycle : activity.walking || activity.running ? .foot : activity.stationary ? .still : nil
                    guard let kind else { continue }
                    spans.append(MotionSpan(start: activity.startDate, end: index + 1 < found.count ? found[index + 1].startDate : end, kind: kind))
                }
                done.resume(returning: spans)
            }
        }
    }

    /// The share of the ride's stops that were made at a stop for buses or trains; nil without an answer.
    private func served(_ ride: Ride) async -> Double? {
        guard ride.stops.count >= 2 else { return nil }
        // Six of them, spread over the ride, say enough.
        let step = max(Double(ride.stops.count) / 6, 1)
        let chosen = stride(from: 0, to: Double(ride.stops.count), by: step).map { ride.stops[Int($0)].place }
        var hits = 0, answers = 0
        for place in chosen {
            let key = String(format: "%.4f %.4f", place.latitude, place.longitude)
            if stops[key] == nil {
                let request = MKLocalPointsOfInterestRequest(center: CLLocationCoordinate2D(place), radius: 45)
                request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.publicTransport])
                do {
                    stops[key] = try await !MKLocalSearch(request: request).start().mapItems.isEmpty
                } catch let error as MKError where error.code == .placemarkNotFound {
                    stops[key] = false
                } catch {
                    continue
                }
            }
            answers += 1
            if stops[key] == true { hits += 1 }
        }
        return answers >= 2 ? Double(hits) / Double(answers) : nil
    }

    /// The person says how it was: this trip, and the others along the same way that no one has put right.
    func correct(_ trip: Trip, to mode: TravelMode) {
        var right = trip
        (right.mode, right.isSure, right.isCorrected) = (mode, true, true)
        if live.contains(where: { $0.id == trip.id }) {
            words.append((trip.start, mode))
            live = live.map { $0.id == trip.id ? right : $0 }
        }
        for (day, trips) in saved {
            let new = trips.map { $0.id == trip.id ? right : $0.isCorrected || mode == .foot ? $0 : Journeys.remembered($0, [right]) }
            guard new != trips else { continue }
            saved[day] = new
            save(day)
        }
        publish()
    }

    // MARK: Files

    private static func folder(_ account: UUID) -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Routes-\(account.uuidString)", isDirectory: true)
    }

    private static let protection = FileProtectionType.completeUntilFirstUserAuthentication

    private func ready() -> URL? {
        guard !isDemo, let account, var folder = Self.folder(account) else { return nil }
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: Self.protection])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
        }
        return folder
    }

    private func name(_ day: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d.json", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func save(_ day: Date) {
        guard let folder = ready(), let trips = saved[day], let data = try? JSONEncoder().encode(trips) else { return }
        try? data.write(to: folder.appendingPathComponent(name(day)), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func append(_ lines: String) {
        guard let file = ready()?.appendingPathComponent("open.txt") else { return }
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(lines.utf8))
        } else {
            FileManager.default.createFile(atPath: file.path, contents: Data(lines.utf8), attributes: [.protectionKey: Self.protection])
        }
    }

    private func rewrite() {
        guard let file = ready()?.appendingPathComponent("open.txt") else { return }
        try? FileManager.default.removeItem(at: file)
        append(positions.map { String(format: "%.1f %.6f %.6f %.0f\n", $0.time.timeIntervalSince1970, $0.place.latitude, $0.place.longitude, $0.accuracy) }.joined())
    }

    private func load() {
        guard let account, let folder = Self.folder(account), let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasSuffix(".json") {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)), let trips = try? JSONDecoder().decode([Trip].self, from: data),
                  let first = trips.first else { continue }
            saved[calendar.startOfDay(for: first.start)] = trips
        }
        if let text = try? String(contentsOf: folder.appendingPathComponent("open.txt"), encoding: .utf8) {
            positions = text.split(separator: "\n").compactMap { line in
                let parts = line.split(separator: " ").compactMap { Double($0) }
                guard parts.count == 4 else { return nil }
                return RoutePoint(time: Date(timeIntervalSince1970: parts[0]), place: Place(latitude: parts[1], longitude: parts[2]), accuracy: parts[3])
            }
        }
        here = positions.last?.place
        publish()
        // The app was closed on the way: what it had is a trip of its own.
        if let last = positions.last, Date.now.timeIntervalSince(last.time) > Self.restAfter { read(finished: true) }
    }
}

extension RouteStore: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { take(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        MainActor.assumeIsolated { wake() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        MainActor.assumeIsolated { if visit.departureDate != .distantFuture { wake() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            checkAccess()
            guard isOn, access != .unasked else { return }
            if access == .denied { return rest(for: .good) }
            begin()
            askForAlways()
        }
    }
}

extension CLLocationCoordinate2D {
    init(_ place: Place) { self.init(latitude: place.latitude, longitude: place.longitude) }
}

extension Place {
    init(_ coordinate: CLLocationCoordinate2D) { self.init(latitude: coordinate.latitude, longitude: coordinate.longitude) }
}
