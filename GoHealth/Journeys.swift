import Foundation

/**
 From the phone's positions to journeys: where one stood still, where one moved, and how. On foot, by bicycle or in a
 vehicle comes from the motion sensor, with the speed as a check and as the answer when the sensor has none. Which vehicle
 it was comes from how it moved: a train never turns sharply, disappears under the ground and stops far apart; a bus stops
 often, for a while, and at bus stops; what is left is a car. A bus and a car can look the same, so every guess says
 whether it is sure, and what the person has corrected is remembered for the same way. Foundation only, so the tests can
 run it with swiftc.
 */
enum TravelMode: String, Codable, CaseIterable, Identifiable {
    case foot, bicycle, bus, train, car

    var id: Self { self }
}

struct Place: Codable, Equatable, Hashable {
    var latitude: Double
    var longitude: Double

    /// Metres between two places, exact enough within a country.
    func distance(to other: Place) -> Double {
        let (x, y) = offset(to: other)
        return (x * x + y * y).squareRoot()
    }

    /// Metres east and north to another place.
    func offset(to other: Place) -> (x: Double, y: Double) {
        let north = 111_195.0
        let shrink = cos((latitude + other.latitude) / 2 * .pi / 180)
        return ((other.longitude - longitude) * north * shrink, (other.latitude - latitude) * north)
    }

    func moved(toward other: Place, by share: Double) -> Place {
        Place(latitude: latitude + (other.latitude - latitude) * share, longitude: longitude + (other.longitude - longitude) * share)
    }
}

/// One position from the phone.
struct RoutePoint: Equatable {
    var time: Date
    var place: Place
    /// The radius in metres the phone vouches for.
    var accuracy: Double
}

/// What the motion sensor said, and until when.
struct MotionSpan: Equatable {
    enum Kind { case still, foot, bicycle, vehicle }
    var start: Date
    var end: Date
    var kind: Kind
}

/// A stretch in one way of moving, with its line on the map.
struct Trip: Codable, Equatable, Identifiable {
    struct Spot: Codable, Equatable {
        var place: Place
        /// Seconds since the trip began.
        var after: Double
    }

    var start: Date
    var end: Date
    var mode: TravelMode
    /// Whether the way of moving is clear; false invites a look.
    var isSure: Bool
    /// The person's own word, which no later reading changes.
    var isCorrected = false
    var meters: Double
    var path: [Spot]

    var id: Date { start }
    var from: Place { path[0].place }
    var to: Place { path[path.count - 1].place }

    /// Where one was at a time of the trip.
    func place(at time: Date) -> Place {
        let after = time.timeIntervalSince(start)
        guard let next = path.firstIndex(where: { $0.after >= after }) else { return to }
        guard next > 0 else { return from }
        let one = path[next - 1], two = path[next]
        return one.place.moved(toward: two.place, by: two.after > one.after ? (after - one.after) / (two.after - one.after) : 1)
    }

    /// How much of the line one had behind one at a time of the trip, 0 to 1.
    func share(at time: Date) -> Double {
        let after = time.timeIntervalSince(start)
        guard after > 0 else { return 0 }
        var behind = 0.0, whole = 0.0
        for (one, two) in zip(path, path.dropFirst()) {
            let long = one.place.distance(to: two.place)
            whole += long
            if two.after <= after { behind += long } else if one.after < after { behind += long * (after - one.after) / (two.after - one.after) }
        }
        return whole > 0 ? min(behind / whole, 1) : 1
    }

    /// The same way as another, there or back.
    func follows(_ other: Trip) -> Bool {
        let near = 250.0
        return (from.distance(to: other.from) < near && to.distance(to: other.to) < near)
            || (from.distance(to: other.to) < near && to.distance(to: other.from) < near)
    }
}

/// How a vehicle moved.
struct Ride: Equatable {
    var meters = 0.0
    var seconds = 0.0
    /// The speed it reached and kept, in metres a second.
    var top = 0.0
    /// Turns tighter than rails allow.
    var turns = 0
    /// Where it stood still on the way, and for how long.
    var stops: [(place: Place, seconds: Double)] = []
    /// The part of the way without positions, as in a tunnel.
    var hidden = 0.0
    var walkedBefore = false
    var walkedAfter = false

    static func == (one: Ride, two: Ride) -> Bool {
        one.meters == two.meters && one.top == two.top && one.turns == two.turns && one.stops.count == two.stops.count
    }

    /// The likeliest vehicle. `served` is the share of the stops made at a stop for buses or trains, nil when unknown.
    func mode(served: Double? = nil) -> (mode: TravelMode, isSure: Bool) {
        let kilometers = max(meters / 1_000, 0.1), average = meters / max(seconds, 1)
        let dwell = stops.map(\.seconds).sorted(), typical = dwell.isEmpty ? 0 : dwell[dwell.count / 2]
        let often = Double(stops.count) / kilometers
        let straight = Double(turns) / kilometers < 0.12
        var train = 0.0, bus = 0.0, car = 1.5
        // Faster than any road allows, or under the ground from one walk to the next.
        if top > 38 { train += 4 }
        if hidden > 0.3 && meters > 600 && walkedBefore && walkedAfter { train += 4 }
        if straight && meters > 2_000 { train += 2 }
        if straight && !stops.isEmpty && often < 1.6 && (12...150).contains(typical) { train += 1 }
        if walkedBefore && walkedAfter { train += 0.5; bus += 0.5 } else if !walkedBefore && !walkedAfter { car += 0.75 }
        if !straight { car += 0.5; bus += 0.5; train -= 2 }
        if often >= 1 && average < 9.5 { bus += 1 }
        if stops.count >= 2 && (9...50).contains(typical) { bus += 0.5 }
        if often < 1 { car += 0.5 }
        // Without word of the bus stops, many short stops are the best sign there is.
        if served == nil && stops.count >= 5 && often >= 1.8 { bus += 0.75 }
        if top > 30 { bus -= 3 }
        if let served, stops.count >= 2 {
            if served >= 0.6 { bus += stops.count >= 3 ? 2.5 : 1.5; train += 1; car -= 0.5 } else if served < 0.35 { bus -= 1.5; train -= 1; car += 0.5 }
        }
        let ranked = [(TravelMode.train, train), (.bus, bus), (.car, car)].sorted { $0.1 > $1.1 }
        // A short ride has too little to go by.
        return (ranked[0].0, ranked[0].1 - ranked[1].1 >= 1 && (meters > 800 || ranked[0].1 >= 4))
    }
}

enum Journeys {
    /// Standing within this many metres for this long ends a trip.
    static let still = (meters: 60.0, seconds: 240.0)
    /// On foot no one keeps a higher speed than this, in metres a second.
    private static let fastestRun = 5.5
    private static let fastestBicycle = 13.0

    /// The trips in the positions, in order, each with how it moved when it was a vehicle.
    static func read(_ raw: [RoutePoint], motion: [MotionSpan], known: [Trip] = []) -> [(trip: Trip, ride: Ride?)] {
        let points = clean(raw)
        var found: [(trip: Trip, ride: Ride?)] = []
        for part in moves(points) {
            var legs = legs(part, motion: motion)
            for index in legs.indices {
                guard let trip = trip(legs[index].points, mode: legs[index].mode) else { continue }
                var made = trip, ride: Ride?
                if legs[index].mode == .car {
                    var how = Self.ride(legs[index].points)
                    how.walkedBefore = index > 0 && legs[index - 1].mode == .foot && length(legs[index - 1].points) > 60
                    how.walkedAfter = index + 1 < legs.count && legs[index + 1].mode == .foot && length(legs[index + 1].points) > 60
                    (made.mode, made.isSure) = how.mode()
                    legs[index].mode = .car
                    ride = how
                }
                // What is known needs no more looking into.
                let settled = remembered(made, known)
                found.append((settled, settled == made ? ride : nil))
            }
        }
        return found
    }

    /// A way the person has put right before counts more than any guess.
    static func remembered(_ trip: Trip, _ known: [Trip]) -> Trip {
        guard trip.mode != .foot, let before = known.last(where: { $0.isCorrected && $0.follows(trip) }) else { return trip }
        var trip = trip
        trip.mode = before.mode
        trip.isSure = true
        return trip
    }

    // MARK: Positions

    /// In time order, without the vague ones and without jumps away and back.
    static func clean(_ raw: [RoutePoint]) -> [RoutePoint] {
        var points: [RoutePoint] = []
        for point in raw.sorted(by: { $0.time < $1.time }) where point.accuracy > 0 && point.accuracy <= 80 {
            if let last = points.last {
                let seconds = point.time.timeIntervalSince(last.time)
                guard seconds >= 0.5 else { continue }
                // Faster than any train: a jump, or a flight, which has no line on the ground.
                if last.place.distance(to: point.place) / seconds > 95 && seconds < 600 { continue }
            }
            points.append(point)
        }
        guard points.count > 2 else { return points }
        return points.enumerated().compactMap { index, point in
            guard index > 0, index < points.count - 1 else { return point }
            let before = points[index - 1], after = points[index + 1]
            let out = before.place.distance(to: point.place), back = point.place.distance(to: after.place)
            let straight = before.place.distance(to: after.place)
            return out > 60 && back > 60 && straight < min(out, back) * 0.4 ? nil : point
        }
    }

    /// The stretches between the places where one stayed.
    static func moves(_ points: [RoutePoint]) -> [[RoutePoint]] {
        var parts: [[RoutePoint]] = [], part: [RoutePoint] = []
        var index = 0
        func close() {
            if part.count > 1 { parts.append(part) }
            part = []
        }
        while index < points.count {
            var last = index
            while last + 1 < points.count && points[index].place.distance(to: points[last + 1].place) < still.meters { last += 1 }
            if points[last].time.timeIntervalSince(points[index].time) >= still.seconds {
                part.append(points[index])
                close()
                index = last
                // The last position of the stay begins what comes next.
                part = [points[last]]
                index += 1
                continue
            }
            if let before = part.last {
                let seconds = points[index].time.timeIntervalSince(before.time), meters = before.place.distance(to: points[index].place)
                if seconds > 3 * 3_600 || meters / max(seconds, 1) > 95 {
                    // Hours without positions, or a flight.
                    close()
                } else if seconds > still.seconds && meters / seconds < 1.2 {
                    // The phone rested and noticed late that one had left: the way there took as long as the pace after it says.
                    close()
                    var next = index
                    while next + 1 < points.count && points[next].time.timeIntervalSince(points[index].time) < 60 { next += 1 }
                    let pace = length(Array(points[index...next])) / max(points[next].time.timeIntervalSince(points[index].time), 1)
                    if meters < 1_500 {
                        part = [RoutePoint(time: max(points[index].time.addingTimeInterval(-meters / min(max(pace, 1.2), 30)), before.time), place: before.place, accuracy: before.accuracy)]
                    }
                }
            }
            part.append(points[index])
            index += 1
        }
        close()
        return parts
    }

    static func length(_ points: [RoutePoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.place.distance(to: $1.1.place) }
    }

    // MARK: Ways of moving

    private enum Way { case foot, bicycle, vehicle }

    /// The stretch divided where the way of moving changes. A vehicle is a car until its ride has been looked at.
    private static func legs(_ points: [RoutePoint], motion all: [MotionSpan]) -> [(mode: TravelMode, points: [RoutePoint])] {
        // A sensor that slept through most of the stretch says nothing about it.
        let whole = DateInterval(start: points[0].time, end: points[points.count - 1].time)
        let sensed = all.reduce(0) { $0 + ($1.end > $1.start ? whole.intersection(with: DateInterval(start: $1.start, end: $1.end))?.duration ?? 0 : 0) }
        let motion = sensed > whole.duration * 0.3 ? all : []
        let count = points.count - 1
        let meters = (0..<count).map { points[$0].place.distance(to: points[$0 + 1].place) }
        let seconds = (0..<count).map { points[$0 + 1].time.timeIntervalSince(points[$0].time) }
        var ways: [Way?] = Array(repeating: nil, count: count)
        var span = 0
        for index in 0..<count {
            // The speed over about a minute, so a red light or a bad position does not decide.
            var low = index, high = index, far = meters[index], long = seconds[index]
            while long < 50 && (low > 0 || high < count - 1) {
                if low > 0 { low -= 1; far += meters[low]; long += seconds[low] }
                if high < count - 1 { high += 1; far += meters[high]; long += seconds[high] }
            }
            let speed = far / max(long, 1), middle = points[index].time.addingTimeInterval(seconds[index] / 2)
            while span < motion.count && motion[span].end < middle { span += 1 }
            let sensed = span < motion.count && motion[span].start <= middle ? motion[span].kind : nil
            switch sensed {
            // Walking through a train is still the train.
            case .foot: ways[index] = speed > fastestRun ? .vehicle : .foot
            case .bicycle: ways[index] = speed > fastestBicycle ? .vehicle : .bicycle
            case .vehicle: ways[index] = .vehicle
            case .still, nil:
                // Without positions for a while and far away after it: under the ground.
                let hidden = seconds[index] > 75 && meters[index] > 500 && meters[index] > 3 * seconds[index]
                if speed > 8.5 || hidden { ways[index] = .vehicle } else if motion.isEmpty { ways[index] = speed < 3 ? .foot : .bicycle }
            }
        }
        // What the sensor left open goes with what came before it, or else after.
        for index in 1..<max(count, 1) where ways[index] == nil { ways[index] = ways[index - 1] }
        for index in (0..<count).reversed() where ways[index] == nil { ways[index] = index + 1 < count ? ways[index + 1] : .foot }

        struct Run { var way: Way; var steps: Range<Int> }
        var runs: [Run] = []
        for index in 0..<count {
            if let last = runs.last, last.way == ways[index]! { runs[runs.count - 1].steps = last.steps.lowerBound..<(index + 1) } else { runs.append(Run(way: ways[index]!, steps: index..<(index + 1))) }
        }
        func far(_ run: Run) -> Double { meters[run.steps].reduce(0, +) }
        func long(_ run: Run) -> Double { seconds[run.steps].reduce(0, +) }
        /// The part of its metres that went faster than one can run.
        func fast(_ run: Run) -> Double {
            run.steps.reduce(0) { $0 + (meters[$1] > fastestRun * seconds[$1] ? meters[$1] : 0) } / max(far(run), 1)
        }
        /// Too little to be a way of its own: a queue between two drives, or a jump while walking.
        func slight(_ run: Run, at index: Int) -> Bool {
            let wheeled = { (other: Int) in runs.indices.contains(other) && runs[other].way != .foot }
            switch run.way {
            // On foot between two rides, much of it faster than one can run: still aboard.
            case .foot where wheeled(index - 1) && wheeled(index + 1) && fast(run) > 0.3: return true
            case .foot: return wheeled(index - 1) && wheeled(index + 1) ? long(run) < 240 && far(run) < (motion.isEmpty ? 300 : 150) : motion.isEmpty && runs.count > 1 ? far(run) < 260 && long(run) < 100 : far(run) < 40 && long(run) < 60
            case .bicycle, .vehicle: return long(run) < 60 && far(run) < 400 || far(run) < 150
            }
        }
        while runs.count > 1, let index = runs.indices.filter({ slight(runs[$0], at: $0) }).min(by: { far(runs[$0]) < far(runs[$1]) }) {
            let to = index == 0 ? 1 : index == runs.count - 1 ? index - 1 : (far(runs[index - 1]) >= far(runs[index + 1]) ? index - 1 : index + 1)
            runs[to].steps = min(runs[to].steps.lowerBound, runs[index].steps.lowerBound)..<max(runs[to].steps.upperBound, runs[index].steps.upperBound)
            runs.remove(at: index)
            var joined: [Run] = []
            for run in runs {
                if let last = joined.last, last.way == run.way { joined[joined.count - 1].steps = last.steps.lowerBound..<run.steps.upperBound } else { joined.append(run) }
            }
            runs = joined
        }
        // Without the sensor a slow drive looks like a bicycle, so wheels next to wheels are one ride and its top speed tells.
        if motion.isEmpty {
            var joined: [Run] = []
            for run in runs {
                if let last = joined.last, last.way != .foot, run.way != .foot { joined[joined.count - 1] = Run(way: .vehicle, steps: last.steps.lowerBound..<run.steps.upperBound) } else { joined.append(run) }
            }
            runs = joined
            for index in runs.indices where runs[index].way != .foot {
                let how = ride(Array(points[runs[index].steps.lowerBound...runs[index].steps.upperBound]))
                runs[index].way = how.top > 9.5 || how.hidden > 0.3 ? .vehicle : .bicycle
            }
        }
        return runs.map { run in
            let mode: TravelMode = switch run.way { case .foot: .foot; case .bicycle: .bicycle; case .vehicle: .car }
            return (mode, Array(points[run.steps.lowerBound...run.steps.upperBound]))
        }
    }

    /// How the vehicle moved: its top speed, its turns, its stops and the part without positions.
    static func ride(_ points: [RoutePoint]) -> Ride {
        var ride = Ride()
        ride.meters = length(points)
        guard let first = points.first, let last = points.last, points.count > 1 else { return ride }
        ride.seconds = last.time.timeIntervalSince(first.time)
        var speeds: [(speed: Double, seconds: Double)] = [], hidden = 0.0
        var standing: (place: Place, seconds: Double)?
        func close() {
            if let standing, standing.seconds >= 8 { ride.stops.append(standing) }
            standing = nil
        }
        for (one, two) in zip(points, points.dropFirst()) {
            let meters = one.place.distance(to: two.place), seconds = two.time.timeIntervalSince(one.time)
            if seconds > 75 && meters > 500 {
                hidden += meters
                close()
            } else if meters / seconds < 1.6 {
                standing = (standing?.place ?? one.place, (standing?.seconds ?? 0) + seconds)
            } else {
                close()
            }
            speeds.append((meters / seconds, seconds))
        }
        close()
        // The beginning and the end of the ride are not stops on the way.
        ride.stops.removeAll { $0.place.distance(to: first.place) < 80 || $0.place.distance(to: last.place) < 80 }
        ride.hidden = ride.meters > 0 ? hidden / ride.meters : 0
        // The speed that 5 % of the time was above.
        speeds.sort { $0.speed > $1.speed }
        var above = 0.0
        for item in speeds {
            above += item.seconds
            ride.top = item.speed
            if above >= ride.seconds * 0.05 { break }
        }
        ride.turns = turns(points)
        return ride
    }

    /// Turns of more than 50 degrees within some 80 metres.
    private static func turns(_ points: [RoutePoint]) -> Int {
        var corners = [points[0].place]
        for point in points where corners[corners.count - 1].distance(to: point.place) >= 40 { corners.append(point.place) }
        guard corners.count > 2 else { return 0 }
        var count = 0, latest = -2
        for index in 1..<(corners.count - 1) {
            let one = corners[index - 1].offset(to: corners[index]), two = corners[index].offset(to: corners[index + 1])
            // In a tunnel the line says nothing about the turns.
            guard hypot(one.x, one.y) < 200, hypot(two.x, two.y) < 200 else { continue }
            let angle = abs(atan2(one.x * two.y - one.y * two.x, one.x * two.x + one.y * two.y)) * 180 / .pi
            if angle > 50 && index > latest + 1 { count += 1; latest = index }
        }
        return count
    }

    // MARK: Lines

    /// A trip with a calm line; nil when it is too short to be one.
    static func trip(_ points: [RoutePoint], mode: TravelMode) -> Trip? {
        guard points.count > 1, let first = points.first, let last = points.last else { return nil }
        // Every position leans on its neighbours, which takes the shiver out of the line.
        let calm = points.enumerated().map { index, point -> Trip.Spot in
            var place = point.place
            if index > 0 && index < points.count - 1 {
                let middle = points[index - 1].place.moved(toward: points[index + 1].place, by: 0.5)
                if place.distance(to: middle) < 40 { place = place.moved(toward: middle, by: 0.5) }
            }
            return Trip.Spot(place: place, after: point.time.timeIntervalSince(first.time))
        }
        let path = thinned(calm, within: 3)
        let meters = zip(calm, calm.dropFirst()).reduce(0) { $0 + $1.0.place.distance(to: $1.1.place) }
        guard meters >= 80 else { return nil }
        return Trip(start: first.time, end: last.time, mode: mode, isSure: true, meters: meters, path: path)
    }

    /// The line without the points that lie on it anyway (Douglas–Peucker).
    static func thinned(_ path: [Trip.Spot], within meters: Double) -> [Trip.Spot] {
        guard path.count > 2 else { return path }
        var keep = Array(repeating: false, count: path.count), open = [(0, path.count - 1)]
        keep[0] = true
        keep[path.count - 1] = true
        while let (from, to) = open.popLast() {
            guard to - from > 1 else { continue }
            let end = path[from].place.offset(to: path[to].place), square = end.x * end.x + end.y * end.y
            var far = 0.0, farthest = from
            for index in (from + 1)..<to {
                let here = path[from].place.offset(to: path[index].place)
                let along = square == 0 ? 0 : min(max((here.x * end.x + here.y * end.y) / square, 0), 1)
                let away = hypot(here.x - along * end.x, here.y - along * end.y)
                if away > far { (far, farthest) = (away, index) }
            }
            if far > meters {
                keep[farthest] = true
                open.append((from, farthest))
                open.append((farthest, to))
            }
        }
        return zip(path, keep).filter(\.1).map(\.0)
    }
}

/// The ground one has walked on, as squares of some forty metres.
struct WalkedGround {
    private struct Square: Hashable { let x: Int; let y: Int }
    private var squares: Set<Square> = []

    var isEmpty: Bool { squares.isEmpty }

    private static func square(_ place: Place) -> Square {
        // A degree of longitude is shorter in the north; whole degrees of latitude keep the squares in line.
        let shrink = cos(place.latitude.rounded() * .pi / 180)
        return Square(x: Int((place.longitude * 111_195 * shrink / 40).rounded(.down)), y: Int((place.latitude * 111_195 / 40).rounded(.down)))
    }

    private static func steps(_ trip: Trip) -> [Place] {
        zip(trip.path, trip.path.dropFirst()).flatMap { one, two -> [Place] in
            let count = max(Int(one.place.distance(to: two.place) / 20), 1)
            return (0..<count).map { one.place.moved(toward: two.place, by: (Double($0) + 0.5) / Double(count)) }
        }
    }

    mutating func walk(_ trip: Trip) {
        guard trip.mode == .foot else { return }
        for place in Self.steps(trip) { squares.insert(Self.square(place)) }
    }

    /// The metres of a walk where one has not been before.
    func fresh(_ trip: Trip) -> Double {
        guard trip.mode == .foot else { return 0 }
        let steps = Self.steps(trip)
        let new = steps.filter { place in
            let here = Self.square(place)
            return !(-1...1).contains { x in (-1...1).contains { y in squares.contains(Square(x: here.x + x, y: here.y + y)) } }
        }
        return steps.isEmpty ? 0 : trip.meters * Double(new.count) / Double(steps.count)
    }
}
