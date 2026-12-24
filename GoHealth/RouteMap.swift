import MapKit
import SwiftUI

/// How a way of moving looks: the walk in the page's green, the rest in colours told apart also by the colour-blind.
extension TravelMode {
    var color: Color {
        switch self {
        case .foot: BalancePalette.distance
        case .bicycle: Color(red: 0.94, green: 0.63, blue: 0.13)
        case .bus: Color(red: 0.23, green: 0.48, blue: 0.91)
        case .train: Color(red: 0.56, green: 0.18, blue: 0.54)
        case .car: Color(red: 0.45, green: 0.48, blue: 0.54)
        }
    }

    var symbol: String {
        switch self {
        case .foot: "figure.walk"
        case .bicycle: "bicycle"
        case .bus: "bus.fill"
        case .train: "tram.fill"
        case .car: "car.fill"
        }
    }

    var title: String {
        switch self {
        case .foot: "Till fots"
        case .bicycle: "Cykel"
        case .bus: "Buss"
        case .train: "Tåg"
        case .car: "Bil"
        }
    }
}

/// How much of the day's lines has been drawn, 0 to 1; only what counts along with it listens.
@MainActor
final class RouteClock: ObservableObject {
    @Published var progress = 0.0
}

/**
 The map on Distans: the day's way draws itself from the first step to the last, the walks bright and wide and the rides
 thin; the walks of other days lie faintly under it. A dashed ring round where one is shows how far there is to go: out to
 it and home again reaches the day's goal. A tap on a line picks that trip.
 */
struct RouteMap: UIViewRepresentable {
    struct Picture: Equatable {
        /// A new one is drawn from the beginning; the same one with other trips just changes.
        var id: String
        var trips: [Trip]
        /// Changes with the trips, so that they need not be compared.
        var version: Int
        /// Earlier walks, asked for only when the map is laid out anew.
        var before: () -> [[Place]] = { [] }
        /// Every day at once: thin lines that grow stronger where one has walked often.
        var isAll = false
        var here: Place?
        /// The ring's radius in metres.
        var reach: Double?

        static func == (one: Picture, two: Picture) -> Bool {
            one.id == two.id && one.version == two.version && one.trips.count == two.trips.count && one.here == two.here && one.reach == two.reach
        }
    }

    let picture: Picture
    let clock: RouteClock
    @Binding var picked: Trip.ID?
    /// A time the finger holds.
    let held: Date?
    /// What the card covers at the bottom.
    let covered: CGFloat
    let still: Bool

    func makeCoordinator() -> Painter { Painter() }

    func makeUIView(context: Context) -> MKMapView {
        let map = LaidOutMap()
        let look = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        look.showsTraffic = false
        map.preferredConfiguration = look
        map.overrideUserInterfaceStyle = .light
        map.showsCompass = false
        map.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Painter.tap(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)
        context.coordinator.map = map
        map.laidOut = { [weak painter = context.coordinator] in painter?.update() }
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.wanted = self
        context.coordinator.update()
    }

    static func dismantleUIView(_ map: MKMapView, coordinator: Painter) { coordinator.stop() }

    /// Says when it has a size, which the first view of the map needs.
    final class LaidOutMap: MKMapView {
        var laidOut: (() -> Void)?
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0, let laidOut else { return }
            self.laidOut = nil
            DispatchQueue.main.async(execute: laidOut)
        }
    }

    // MARK: Painter

    @MainActor
    final class Painter: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        /// One trip on the map: its lines over each other and how far along them each place lies.
        private final class Line {
            let trip: Trip
            var overlays: [MKPolyline] = []
            var renderers: [MKPolylineRenderer] = []
            /// The part drawn, 0 to 1.
            var drawn: CGFloat = 0
            var along: [Double] = [0]
            /// Its part of the drawing, on the clock.
            var turn = 0.0...1.0

            init(_ trip: Trip) {
                self.trip = trip
                for (one, two) in zip(trip.path, trip.path.dropFirst()) { along.append(along[along.count - 1] + one.place.distance(to: two.place)) }
            }

            func place(at share: Double) -> Place {
                let far = share * along[along.count - 1]
                guard let next = along.firstIndex(where: { $0 >= far }), next > 0 else { return share > 0.5 ? trip.to : trip.from }
                let long = along[next] - along[next - 1]
                return trip.path[next - 1].place.moved(toward: trip.path[next].place, by: long > 0 ? (far - along[next - 1]) / long : 1)
            }
        }

        weak var map: MKMapView?
        var wanted: RouteMap?
        private var shown: Picture?
        private var shownPick: Trip.ID?
        private var shownHeld: Date?
        private var lines: [Line] = []
        private var styles: [ObjectIdentifier: (color: UIColor, width: CGFloat, alpha: CGFloat)] = [:]
        private var ring: MKCircle?
        private var ringRenderer: MKCircleRenderer?
        private var head = Head()
        private var arrival: Task<Void, Never>?
        /// The person has moved the map since it last moved by itself.
        private var hasMoved = false
        private var link: CADisplayLink?
        private var began: CFTimeInterval = 0
        private var length: CFTimeInterval = 3

        func stop() {
            link?.invalidate()
            link = nil
        }

        func mapView(_ map: MKMapView, regionWillChangeAnimated animated: Bool) {
            if map.subviews.first?.gestureRecognizers?.contains(where: { $0.state == .began || $0.state == .changed }) == true { hasMoved = true }
        }

        func update() {
            guard let map, map.bounds.width > 0, let wanted else { return }
            if shown != wanted.picture {
                let isNew = shown?.id != wanted.picture.id || shown?.trips.isEmpty != wanted.picture.trips.isEmpty
                lay(wanted.picture, on: map, drawn: !isNew || wanted.still)
                if isNew {
                    // The card takes its height from the same trips, so the map waits a moment to know what it covers.
                    arrival?.cancel()
                    if !wanted.still && !lines.isEmpty { count(0) }
                    arrival = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(180))
                        guard let self, !Task.isCancelled, let map = self.map, let wanted = self.wanted else { return }
                        self.arrival = nil
                        self.look(at: self.overview(wanted.picture), on: map, arriving: !wanted.still)
                        if !wanted.still && !self.lines.isEmpty { self.draw() }
                    }
                }
            }
            if abs(map.layoutMargins.bottom - wanted.covered) > 1 {
                // Keeps the map's own signs above the card.
                map.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: wanted.covered, right: 16)
                if arrival == nil && wanted.picked == nil && !hasMoved { look(at: overview(wanted.picture), on: map, arriving: false) }
            }
            if shownPick != wanted.picked {
                shownPick = wanted.picked
                finish()
                emphasise()
                if let line = lines.first(where: { $0.trip.id == wanted.picked }) {
                    look(at: Self.rect(line.trip.path.map(\.place)), on: map, arriving: false)
                    map.moveHead(head, to: line.trip.to)
                    head.mode = line.trip.mode
                } else {
                    look(at: overview(wanted.picture), on: map, arriving: false)
                    settle()
                }
            }
            if shownHeld != wanted.held {
                shownHeld = wanted.held
                finish()
                if let time = wanted.held { hold(time) } else { lines.forEach { set($0, 1) }; settle() }
            }
        }

        // MARK: Lines

        private func lay(_ picture: Picture, on map: MKMapView, drawn: Bool) {
            stop()
            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations)
            styles = [:]
            shown = picture
            func add(_ places: [Place], _ color: UIColor, _ width: CGFloat, _ alpha: CGFloat) -> MKPolyline {
                let line = MKPolyline(coordinates: places.map { CLLocationCoordinate2D($0) }, count: places.count)
                styles[ObjectIdentifier(line)] = (color, width, alpha)
                map.addOverlay(line, level: .aboveRoads)
                return line
            }
            let green = UIColor(TravelMode.foot.color)
            let before = MKMultiPolyline(picture.before().map { MKPolyline(coordinates: $0.map { CLLocationCoordinate2D($0) }, count: $0.count) })
            if !before.polylines.isEmpty { map.addOverlay(before, level: .aboveRoads) }
            // The rides under the walks.
            lines = picture.trips.map(Line.init)
            for line in lines.sorted(by: { $0.trip.mode != .foot && $1.trip.mode == .foot }) {
                let places = line.trip.path.map(\.place), color = UIColor(line.trip.mode.color)
                line.overlays = switch (picture.isAll, line.trip.mode == .foot) {
                case (true, true): [add(places, green, 9, 0.12), add(places, green, 3.5, 0.55)]
                case (true, false): [add(places, color, 2, 0.35)]
                case (false, true): [add(places, UIColor(DailyGoalPage.distance.light), 17, 0.28), add(places, .white, 8.5, 0.95), add(places, green, 5.5, 1)]
                case (false, false): [add(places, .white, 5.5, 0.9), add(places, color, 3, 0.9)]
                }
                line.drawn = drawn ? 1 : 0
            }
            ring = nil
            ringRenderer = nil
            if drawn { arrive() }
            // Walks take their time, rides pass by.
            let weights = lines.map { max($0.trip.meters, 200) * ($0.trip.mode == .foot ? 1 : 0.3) }, sum = max(weights.reduce(0, +), 1)
            var at = 0.0
            for (line, weight) in zip(lines, weights) {
                line.turn = at...min(at + weight / sum, 1)
                at += weight / sum
            }
            length = picture.isAll ? 4.5 : min(2.6 + Double(lines.count) * 0.45, 5)
            if drawn { count(1) }
        }

        private func set(_ line: Line, _ share: CGFloat) {
            guard line.drawn != share else { return }
            line.drawn = share
            for renderer in line.renderers {
                renderer.strokeEnd = share
                renderer.setNeedsDisplay()
            }
        }

        /// The picked line keeps its strength and the others step back.
        private func emphasise() {
            for line in lines {
                let quiet = shownPick != nil && line.trip.id != shownPick
                for renderer in line.renderers {
                    renderer.alpha = (styles[ObjectIdentifier(renderer.polyline)]?.alpha ?? 1) * (quiet ? 0.22 : 1)
                    renderer.setNeedsDisplay()
                }
            }
        }

        func mapView(_ map: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let circle = overlay as? MKCircle {
                let renderer = MKCircleRenderer(circle: circle)
                renderer.strokeColor = UIColor(BalancePalette.distance)
                renderer.fillColor = UIColor(BalancePalette.distance).withAlphaComponent(0.05)
                renderer.lineWidth = 2.5
                renderer.lineDashPattern = [2, 7]
                renderer.lineCap = .round
                ringRenderer = renderer
                return renderer
            }
            if let many = overlay as? MKMultiPolyline {
                let renderer = MKMultiPolylineRenderer(multiPolyline: many)
                renderer.strokeColor = UIColor(TravelMode.foot.color)
                renderer.lineWidth = 4
                renderer.alpha = 0.22
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            guard let polyline = overlay as? MKPolyline, let style = styles[ObjectIdentifier(polyline)] else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: polyline)
            renderer.strokeColor = style.color
            renderer.lineWidth = style.width
            renderer.alpha = style.alpha
            renderer.lineCap = .round
            renderer.lineJoin = .round
            if let line = lines.first(where: { $0.overlays.contains { $0 === polyline } }) {
                renderer.strokeEnd = line.drawn
                line.renderers.append(renderer)
            }
            return renderer
        }

        // MARK: Drawing itself

        private func draw() {
            count(0)
            if shown?.isAll != true, let first = lines.first, let map {
                head.mode = first.trip.mode
                map.moveHead(head, to: first.trip.from)
            }
            stop()
            began = CACurrentMediaTime() + 0.7
            let link = CADisplayLink(target: self, selector: #selector(step))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        @objc private func step() {
            let time = min(max((CACurrentMediaTime() - began) / length, 0), 1)
            guard time > 0 else { return }
            // Sets off and arrives softly.
            let progress = time * time * (3 - 2 * time)
            for line in lines {
                let part = (progress - line.turn.lowerBound) / max(line.turn.upperBound - line.turn.lowerBound, 0.0001)
                set(line, min(max(part, 0), 1))
                if shown?.isAll != true && part > 0 && part <= 1 {
                    head.mode = line.trip.mode
                    map?.moveHead(head, to: line.place(at: part))
                }
            }
            wanted?.clock.progress = progress
            if time >= 1 { finish() }
        }

        /// Not in the middle of an update of the page, which this may be called from.
        private func count(_ progress: Double) {
            let clock = wanted?.clock
            DispatchQueue.main.async { if clock?.progress != progress { clock?.progress = progress } }
        }

        /// To the end of the drawing at once, when it is not there.
        private func finish() {
            guard link != nil else { return }
            stop()
            lines.forEach { set($0, 1) }
            count(1)
            arrive()
        }

        /// The head where one is now, the rides' signs and the ring to walk to.
        private func arrive() {
            guard let map, let shown else { return }
            settle()
            guard !shown.isAll else { return }
            for line in lines where line.trip.mode != .foot { map.addAnnotation(Sign(line.trip, at: line.place(at: 0.5))) }
            guard let here = shown.here, let reach = shown.reach, ring == nil else { return }
            let circle = MKCircle(center: CLLocationCoordinate2D(here), radius: reach)
            ring = circle
            map.addOverlay(circle, level: .aboveRoads)
            // Up to the right on the ring.
            let north = reach * 0.707 / 111_195
            map.addAnnotation(Flag(at: Place(latitude: here.latitude + north, longitude: here.longitude + north / cos(here.latitude * .pi / 180))))
        }

        private func settle() {
            guard let map, let shown else { return }
            if let here = shown.here, !shown.isAll {
                head.mode = .foot
                map.moveHead(head, to: here)
            } else {
                map.removeAnnotation(head)
            }
        }

        /// The day as it was at a time: the lines up to it, and the head there.
        private func hold(_ time: Date) {
            guard let map else { return }
            for line in lines { set(line, line.trip.start > time ? 0 : line.trip.share(at: time)) }
            guard let line = lines.last(where: { $0.trip.start <= time }) ?? lines.first else { return }
            head.mode = line.trip.mode
            map.moveHead(head, to: line.trip.place(at: max(time, line.trip.start)))
        }

        // MARK: Camera

        private static func rect(_ places: [Place]) -> MKMapRect {
            places.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint(CLLocationCoordinate2D($1)), size: MKMapSize(width: 1, height: 1))) }
        }

        /// The day's walks and the ring; the rides when there were no walks.
        private func overview(_ picture: Picture) -> MKMapRect {
            let walks = picture.trips.filter { $0.mode == .foot }
            var rect = Self.rect((walks.isEmpty ? picture.trips : walks).flatMap { $0.path.map(\.place) })
            if let here = picture.here, !picture.isAll {
                let circle = MKCircle(center: CLLocationCoordinate2D(here), radius: picture.reach ?? 600)
                rect = rect.union(circle.boundingMapRect)
            }
            // Before there is any position: Sweden.
            return rect.isNull ? MKMapRect(origin: MKMapPoint(CLLocationCoordinate2D(latitude: 69, longitude: 8)), size: MKMapSize(width: 14_000_000, height: 26_000_000)) : rect
        }

        private func look(at rect: MKMapRect, on map: MKMapView, arriving: Bool) {
            let least = 900 * MKMapPointsPerMeterAtLatitude(rect.origin.coordinate.latitude)
            let rect = rect.insetBy(dx: min(0, (rect.width - least) / 2), dy: min(0, (rect.height - least) / 2))
            hasMoved = false
            let before = map.camera.copy() as! MKMapCamera
            let edges = UIEdgeInsets(top: map.safeAreaInsets.top + 28, left: 34, bottom: (wanted?.covered ?? 0) + 24, right: 34)
            map.setVisibleMapRect(rect, edgePadding: edges, animated: false)
            let goal = map.camera.copy() as! MKMapCamera
            goal.pitch = 38
            goal.centerCoordinateDistance *= 1.08
            guard wanted?.still != true else { return map.setCamera(goal, animated: false) }
            if arriving {
                let above = goal.copy() as! MKMapCamera
                above.pitch = 0
                above.heading = -24
                above.centerCoordinateDistance *= 1.9
                map.setCamera(above, animated: false)
            } else {
                map.setCamera(before, animated: false)
            }
            UIView.animate(withDuration: arriving ? 2.4 : 1.1, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) { map.camera = goal }
        }

        // MARK: Taps

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let map, let wanted, !wanted.picture.isAll else { return }
            let point = gesture.location(in: map)
            var best: (id: Trip.ID, far: CGFloat)?
            for line in lines {
                let points = line.trip.path.map { map.convert(CLLocationCoordinate2D($0.place), toPointTo: map) }
                for (one, two) in zip(points, points.dropFirst()) {
                    let x = two.x - one.x, y = two.y - one.y, square = x * x + y * y
                    let along = square > 0 ? min(max(((point.x - one.x) * x + (point.y - one.y) * y) / square, 0), 1) : 0
                    let far = hypot(point.x - one.x - along * x, point.y - one.y - along * y)
                    if far < 26 && far < (best?.far ?? .infinity) { best = (line.trip.id, far) }
                }
            }
            wanted.picked = best?.id == wanted.picked ? nil : best?.id
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        // MARK: Marks

        func mapView(_ map: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            switch annotation {
            case let head as Head:
                let view = map.dequeueReusableAnnotationView(withIdentifier: "head") as? HeadView ?? HeadView(annotation: head, reuseIdentifier: "head")
                view.annotation = head
                view.show(head.mode, still: wanted?.still ?? false)
                head.view = view
                return view
            case let sign as Sign:
                return badge(sign, "sign", symbol: sign.trip.mode.symbol, color: UIColor(sign.trip.mode.color), asks: !sign.trip.isSure, on: map)
            case let flag as Flag:
                return badge(flag, "flag", symbol: "flag.fill", color: UIColor(BalancePalette.distance), asks: false, on: map)
            default: return nil
            }
        }

        private func badge(_ annotation: MKAnnotation, _ name: String, symbol: String, color: UIColor, asks: Bool, on map: MKMapView) -> MKAnnotationView {
            let view = map.dequeueReusableAnnotationView(withIdentifier: name) ?? MKAnnotationView(annotation: annotation, reuseIdentifier: name)
            view.annotation = annotation
            view.isEnabled = false
            view.displayPriority = .required
            let size = CGSize(width: 34, height: 34)
            view.image = UIGraphicsImageRenderer(size: size).image { context in
                let circle = CGRect(x: 4, y: 4, width: 26, height: 26)
                context.cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.22).cgColor)
                UIColor.white.setFill()
                context.cgContext.fillEllipse(in: circle)
                context.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
                color.setFill()
                context.cgContext.fillEllipse(in: circle.insetBy(dx: 2, dy: 2))
                let mark = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))?.withTintColor(.white, renderingMode: .alwaysOriginal)
                if let mark { mark.draw(at: CGPoint(x: circle.midX - mark.size.width / 2, y: circle.midY - mark.size.height / 2)) }
                if asks {
                    let dot = CGRect(x: 20, y: 0, width: 14, height: 14)
                    UIColor.white.setFill()
                    context.cgContext.fillEllipse(in: dot)
                    let mark = UIImage(systemName: "questionmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))?.withTintColor(color, renderingMode: .alwaysOriginal)
                    mark?.draw(in: dot.insetBy(dx: 1, dy: 1))
                }
            }
            return view
        }
    }
}

private final class Head: MKPointAnnotation {
    weak var view: HeadView?
    var mode = TravelMode.foot {
        didSet { if mode != oldValue { view?.show(mode, still: nil) } }
    }
}

private final class Sign: MKPointAnnotation {
    let trip: Trip
    init(_ trip: Trip, at place: Place) {
        self.trip = trip
        super.init()
        coordinate = CLLocationCoordinate2D(place)
    }
}

private final class Flag: MKPointAnnotation {
    init(at place: Place) {
        super.init()
        coordinate = CLLocationCoordinate2D(place)
    }
}

private extension MKMapView {
    func moveHead(_ head: Head, to place: Place) {
        head.coordinate = CLLocationCoordinate2D(place)
        if !annotations.contains(where: { $0 === head }) { addAnnotation(head) }
    }
}

/// Where one is: a dot in the colour of the way of moving, with a slow pulse.
private final class HeadView: MKAnnotationView {
    private let pulse = CALayer(), dot = CALayer()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 22, height: 22)
        isEnabled = false
        displayPriority = .required
        zPriority = .max
        for layer in [pulse, dot] {
            layer.frame = bounds
            layer.cornerRadius = 11
            self.layer.addSublayer(layer)
        }
        dot.borderColor = UIColor.white.cgColor
        dot.borderWidth = 3.5
        dot.shadowOpacity = 0.25
        dot.shadowRadius = 3
        dot.shadowOffset = CGSize(width: 0, height: 1)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ mode: TravelMode, still: Bool?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.backgroundColor = UIColor(mode.color).cgColor
        pulse.backgroundColor = UIColor(mode.color).cgColor
        CATransaction.commit()
        guard let still else { return }
        pulse.removeAllAnimations()
        pulse.opacity = 0
        guard !still else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
        (grow.fromValue, grow.toValue) = (1, 3.4)
        (fade.fromValue, fade.toValue) = (0.45, 0)
        both.animations = [grow, fade]
        both.duration = 2
        both.repeatCount = .infinity
        both.isRemovedOnCompletion = false
        both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pulse.add(both, forKey: "pulse")
    }
}
