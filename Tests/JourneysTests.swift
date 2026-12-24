import Foundation

// Run from the repository root with swiftc -parse-as-library -DDEBUG -O GoHealth/Journeys.swift GoHealth/RouteDemo.swift
// Tests/JourneysTests.swift
@main
enum JourneysTests {
    static let start = Date(timeIntervalSinceReferenceDate: 820_000_000)

    static func check(_ condition: Bool, _ message: String) {
        if !condition { print("FAIL: \(message)"); exit(1) }
    }

    /// Trips after each other with a stay between, and what the motion sensor would have said.
    static func day(_ legs: [(line: RouteDemo.Line, back: Bool, pace: RouteDemo.Pace, kind: MotionSpan.Kind)], stay: Double = 30, seed: Int,
                    accuracy: Double = 6) -> (points: [RoutePoint], motion: [MotionSpan]) {
        var dice = RouteDemo.Dice(seed), points: [RoutePoint] = [], motion: [MotionSpan] = [], time = start
        for leg in legs {
            let line = leg.back ? Array(leg.line.places.reversed()) : leg.line.places
            // On foot from where the last one ended.
            if let last = points.last, last.place.distance(to: line[0]) > 60 {
                let walk = RouteDemo.positions([last.place, line[0]], pace: .foot, from: time, accuracy: accuracy, dice: &dice)
                points += walk
                motion.append(MotionSpan(start: time, end: walk.last!.time, kind: .foot))
                time = walk.last!.time.addingTimeInterval(20)
            }
            let part = RouteDemo.positions(line, pace: leg.pace, from: time, accuracy: accuracy, dice: &dice)
            points += part
            // The sensor is a while late, says still now and then in a vehicle, and foot when one walks about in it.
            var at = time.addingTimeInterval(8)
            let end = part.last!.time
            while at < end {
                let long = Double.random(in: 40...200, using: &dice), chance = Double.random(in: 0...1, using: &dice)
                let kind: MotionSpan.Kind = leg.kind == .vehicle && chance < 0.2 ? .still : leg.kind == .vehicle && chance < 0.25 ? .foot : leg.kind
                motion.append(MotionSpan(start: at, end: min(at.addingTimeInterval(long), end), kind: kind))
                at = at.addingTimeInterval(long)
            }
            time = end.addingTimeInterval(stay)
        }
        return (points, motion)
    }

    /// The way of moving that most of the metres got.
    static func main(_ found: [(trip: Trip, ride: Ride?)], served: Double?) -> (TravelMode, Bool, Int) {
        let judged = found.map { item -> (TravelMode, Bool, Double) in
            let guess = item.ride?.mode(served: served) ?? (mode: item.trip.mode, isSure: item.trip.isSure)
            return (guess.mode, guess.isSure, item.trip.meters)
        }
        let totals = Dictionary(grouping: judged, by: \.0).mapValues { $0.reduce(0) { $0 + $1.2 } }
        let top = totals.max { $0.value < $1.value }!.key
        return (top, judged.filter { $0.0 == top }.allSatisfy(\.1), found.count)
    }

    static func main() {
        typealias Case = (line: RouteDemo.Line, pace: RouteDemo.Pace, kind: MotionSpan.Kind, mode: TravelMode, served: Double?)
        let foot: [RouteDemo.Line] = [.odenplanSlussen, .slussenHornstull, .djurgarden, .malarstrand, .haga, .langholmen, .karlberg, .strandvagen, .vitaberg]
        var cases: [Case] = foot.map { ($0, .foot, .foot, .foot, nil) }
        cases += [.cykelKungsholmen, .cykelSolna].map { ($0, .bicycle, .bicycle, .bicycle, nil) }
        cases += [.bussFridhemsplan, .bussMorby].map { ($0, .bus, .vehicle, .bus, 0.8) }
        cases += [.bilNacka, .bilKista, .bussFridhemsplan].map { ($0, .car, .vehicle, .car, 0.2) }
        cases += [(.bilSodertalje, .highway, .vehicle, .car, nil)]
        cases += [.tagSundbyberg, .tagFlemingsberg, .tagBarkarby].map { ($0, .train, .vehicle, .train, 0.9) }

        // The lines are the ones that were fetched, in metres.
        let lengths: [(RouteDemo.Line, Double)] = [(.odenplanSlussen, 4_440), (.djurgarden, 6_180), (.haga, 4_990), (.cykelSolna, 7_740), (.bilNacka, 7_480), (.bilSodertalje, 30_440), (.tagSundbyberg, 6_420), (.tagBarkarby, 14_100)]
        for (line, meters) in lengths {
            let long = zip(line.places, line.places.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
            check(abs(long / meters - 1) < 0.02, "\(line) is \(Int(long)) m, not \(Int(meters))")
        }

        // Every line at its pace, forty times with other lights, stops and errors: with the motion sensor and without it.
        for sensor in [true, false] {
            var right: [TravelMode: (hit: Int, all: Int, sureAndWrong: Int)] = [:]
            for item in cases {
                for seed in 0..<40 {
                    let (points, motion) = day([(item.line, false, item.pace, item.kind)], seed: seed)
                    let found = Journeys.read(points, motion: sensor ? motion : [])
                    guard !found.isEmpty else { check(false, "nothing found on \(item.line)"); return }
                    let (mode, sure, _) = main(found, served: item.served)
                    var sum = right[item.mode] ?? (0, 0, 0)
                    sum.all += 1
                    if mode == item.mode { sum.hit += 1 } else if sure { sum.sureAndWrong += 1 }
                    right[item.mode] = sum
                    let meters = found.reduce(0) { $0 + $1.trip.meters }, true_ = zip(item.line.places, item.line.places.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
                    // Positions ten metres apart cut the corners of a winding path.
                    check(abs(meters / true_ - 1) < 0.10, "\(item.line) \(seed): \(Int(meters)) m of \(Int(true_))")
                }
            }
            for mode in TravelMode.allCases {
                let sum = right[mode]!
                print("\(sensor ? "sensor " : "speed  ") \(mode.rawValue): \(sum.hit) of \(sum.all), sure but wrong \(sum.sureAndWrong)")
                check(Double(sum.hit) >= Double(sum.all) * 0.95, "\(mode.rawValue) is recognised")
                check(Double(sum.sureAndWrong) <= Double(sum.all) * 0.02, "\(mode.rawValue) is not mistaken with certainty")
            }
        }

        // Without word of the bus stops a bus may be a guess, but then it says so.
        for seed in 0..<40 {
            let (points, motion) = day([(.bussMorby, false, .bus, .vehicle)], seed: seed)
            for guess in Journeys.read(points, motion: motion) where guess.trip.mode == .car && guess.trip.isSure {
                check(false, "\(seed): a sure car of \(Int(guess.trip.meters)) m, \(guess.ride!)")
            }
        }

        // A working day: walk, bus, walk, train, with a few minutes' wait now and then.
        for seed in 0..<20 {
            let (points, motion) = day([(.odenplanSlussen, false, .foot, .foot), (.bussFridhemsplan, false, .bus, .vehicle), (.malarstrand, true, .foot, .foot),
                                        (.tagSundbyberg, true, .train, .vehicle)], stay: seed % 2 == 0 ? 45 : 600, seed: seed)
            let found = Journeys.read(points, motion: motion)
            let modes = found.map { $0.ride?.mode(served: $0.trip.meters > 5_500 ? 0.9 : 0.8).mode ?? $0.trip.mode }
            check(modes.filter { $0 == .foot }.count >= 2 && modes.contains(.bus) && modes.contains(.train) && !modes.contains(.car) && !modes.contains(.bicycle), "\(seed): \(found.map { "\($0.trip.mode.rawValue) \(Int($0.trip.meters)) m \(Int($0.trip.end.timeIntervalSince($0.trip.start))) s" })")
            check(zip(found, found.dropFirst()).allSatisfy { $0.trip.end <= $1.trip.start }, "one after the other")
        }

        // Under the ground: a walk, eight minutes without positions, a walk four kilometres on. No sensor is needed.
        var dice = RouteDemo.Dice(3)
        let first = RouteDemo.positions(RouteDemo.Line.strandvagen.places, pace: .foot, from: start, dice: &dice)
        let up = RouteDemo.positions(RouteDemo.Line.langholmen.places, pace: .foot, from: first.last!.time.addingTimeInterval(480), dice: &dice)
        for motion in [[], [MotionSpan(start: start, end: first.last!.time, kind: .foot), MotionSpan(start: up[0].time, end: up.last!.time, kind: .foot)]] {
            let metro = Journeys.read(first + up, motion: motion)
            check(metro.map(\.trip.mode) == [.foot, .train, .foot] && metro[1].trip.isSure, "the underground: \(metro.map(\.trip.mode))")
        }

        // A car through a tunnel is no train: nobody walked right before and after.
        let road = RouteDemo.positions(RouteDemo.Line.bilNacka.places, pace: .car, from: start, dice: &dice)
        let tunnel = road.filter { !(road[200].time...road[420].time).contains($0.time) }
        let driven = Journeys.read(tunnel, motion: [MotionSpan(start: start, end: road.last!.time, kind: .vehicle)])
        check(driven.count == 1 && driven[0].trip.mode == .car, "a road tunnel: \(driven.map(\.trip.mode))")

        // The GPS rests while one stays and wakes 400 metres into the next trip: the start is filled in at that trip's pace.
        for (pace, line, kind) in [(RouteDemo.Pace.foot, RouteDemo.Line.haga, MotionSpan.Kind.foot), (.car, .bilNacka, .vehicle)] {
            let trip = RouteDemo.positions(line.places, pace: pace, from: start.addingTimeInterval(900), dice: &dice)
            let late = trip.filter { $0.place.distance(to: trip[0].place) > 400 || $0.time > trip[80].time }
            let found = Journeys.read([RoutePoint(time: start, place: trip[0].place, accuracy: 10)] + late, motion: [MotionSpan(start: start.addingTimeInterval(900), end: trip.last!.time, kind: kind)])
            check(found.count == 1 && found[0].trip.from == trip[0].place && abs(found[0].trip.start.timeIntervalSince(trip[0].time)) < 240, "woken late: \(found.map(\.trip.mode)) \(found.map { $0.trip.start.timeIntervalSince(start) })")
        }

        // Two hours at home with a shivering position is no trip, nor is a jump away and back.
        var home: [RoutePoint] = []
        for minute in 0..<120 {
            let away = minute == 50 ? 0.004 : 0
            home.append(RoutePoint(time: start.addingTimeInterval(Double(minute) * 60), place: Place(latitude: 59.3429 + Double.random(in: -0.0002...0.0002, using: &dice) + away,
                                                                                                    longitude: 18.0496 + Double.random(in: -0.0003...0.0003, using: &dice)), accuracy: 20))
        }
        check(Journeys.read(home, motion: []).isEmpty, "at home")
        check(Journeys.read([], motion: []).isEmpty && Journeys.read([home[0]], motion: []).isEmpty, "nothing to read")
        let vague = home.map { RoutePoint(time: $0.time, place: $0.place, accuracy: 1_400) }
        check(Journeys.clean(vague).isEmpty, "too vague to use")

        // A flight has no line on the ground: the walk before and the walk after are two trips.
        let abroad = up.map { RoutePoint(time: $0.time.addingTimeInterval(4_000), place: Place(latitude: $0.place.latitude - 3.7, longitude: $0.place.longitude - 5), accuracy: 8) }
        let flown = Journeys.read(first + abroad, motion: [])
        check(flown.map(\.trip.mode) == [.foot, .foot] && flown.allSatisfy { $0.trip.meters < 4_000 }, "a flight: \(flown.map { Int($0.trip.meters) })")

        // The same positions again, in any order, change nothing.
        let once = Journeys.read(first + up, motion: []).map(\.trip)
        check(Journeys.read((first + up + first).shuffled(using: &dice), motion: []).map(\.trip) == once, "sent again")

        // What was put right holds for the same way, there and back, but not for others, and never makes a walk a ride.
        var bus = Journeys.trip(RouteDemo.positions(RouteDemo.Line.bussFridhemsplan.places, pace: .bus, from: start, dice: &dice), mode: .car)!
        bus.mode = .bus
        bus.isCorrected = true
        for back in [false, true] {
            let line = RouteDemo.Line.bussFridhemsplan.places
            let ride = RouteDemo.positions(back ? line.reversed() : line, pace: .car, from: start.addingTimeInterval(90_000), dice: &dice)
            let again = Journeys.read(ride, motion: [MotionSpan(start: ride[0].time, end: ride.last!.time, kind: .vehicle)], known: [bus])
            check(again.count == 1 && again[0].trip.mode == .bus && again[0].trip.isSure, "remembered, back: \(back)")
        }
        let elsewhere = Journeys.read(road, motion: [MotionSpan(start: start, end: road.last!.time, kind: .vehicle)], known: [bus])
        check(elsewhere[0].trip.mode == .car, "another way")
        let walked = Journeys.trip(first, mode: .foot)!
        check(Journeys.remembered(walked, [bus]).mode == .foot, "a walk stays a walk")

        // Along the trip by time, and through the file.
        check(walked.place(at: walked.start) == walked.from && walked.place(at: walked.end.addingTimeInterval(60)) == walked.to, "the ends")
        let halfway = walked.place(at: walked.start.addingTimeInterval(walked.end.timeIntervalSince(walked.start) / 2))
        check(halfway.distance(to: walked.from) > 400 && halfway.distance(to: walked.to) > 400, "and between them")
        check(walked.share(at: walked.start) == 0 && walked.share(at: walked.end) == 1 && (0.35...0.65).contains(walked.share(at: walked.start.addingTimeInterval(walked.end.timeIntervalSince(walked.start) / 2))), "the part behind")
        check(try! JSONDecoder().decode([Trip].self, from: JSONEncoder().encode([walked, bus])) == [walked, bus], "saved and read")
        check(walked.path.count < first.count / 2, "a lighter line")

        // New ground: all of it the first time, none of it the second, and only walks count.
        var ground = WalkedGround()
        check(ground.isEmpty && abs(ground.fresh(walked) - walked.meters) < 1, "all new")
        ground.walk(bus)
        check(ground.isEmpty, "a ride wins no ground")
        ground.walk(walked)
        let same = Journeys.trip(RouteDemo.positions(RouteDemo.Line.strandvagen.places, pace: .foot, from: start, dice: &dice), mode: .foot)!
        check(ground.fresh(same) < 40, "been there: \(ground.fresh(same))")
        let other = Journeys.trip(RouteDemo.positions(RouteDemo.Line.haga.places, pace: .foot, from: start, dice: &dice), mode: .foot)!
        check(ground.fresh(other) > other.meters * 0.95, "another part of town")

        // The test account's days: walks every day, all ways of moving, and today over by now.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        for hour in [9.0, 20] {
            let now = calendar.startOfDay(for: start).addingTimeInterval(hour * 3_600), days = RouteDemo.days(now: now, calendar: calendar)
            check(days.count == 30 && days.values.allSatisfy { $0.contains { $0.mode == .foot } }, "thirty days")
            check(Set(days.values.flatMap { $0 }.map(\.mode)) == Set(TravelMode.allCases), "every way of moving")
            check(days[calendar.startOfDay(for: now)]!.allSatisfy { $0.end <= now }, "nothing in the future")
        }
        print("Journeys tests passed.")
    }
}
