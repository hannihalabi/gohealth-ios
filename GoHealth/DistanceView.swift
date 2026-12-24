import SwiftUI

/**
 Distans: a map of where one has been, drawn from the first step of the day to the last, with the kilometres counting up
 beside it. The way to the day's goal is a ring on the map: out to it and home again. Below it the day's trips in a row, on
 foot, by bicycle, bus, train or car; a tap shows one of them and lets the person put it right, and a finger along the row
 plays the day. Every day is a shape of its own, and Alla lays them over each other.

 The kilometres are walking and running from Apple Hälsa, as before; the map comes from RouteStore.
 */
struct DistanceView: View {
    @ObservedObject var health: HealthStore
    var isBeta = false

    @ObservedObject private var routes = RouteStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @StateObject private var clock = RouteClock()
    /// The day shown; nil for all of them.
    @State private var day: Date? = Calendar.current.startOfDay(for: .now)
    @State private var picked: Trip.ID?
    @State private var held: Date?
    @State private var fresh = 0.0
    @State private var covered: CGFloat = 300
    @State private var asksToErase = false

    private static let goal = 8.0
    /// Streets are longer than the straight line between two places.
    private static let detour = 1.3
    private var calendar: Calendar { .current }
    private var today: Date { calendar.startOfDay(for: .now) }

    var body: some View {
        let trips = day.map { routes.days[$0] ?? [] } ?? []
        let kilometers = day.map(walked) ?? shownDays.reduce(0) { $0 + walked($1) }
        let trip = trips.first { $0.id == picked }
        ZStack(alignment: .bottom) {
            RouteMap(picture: picture(trips, kilometers), clock: clock, picked: $picked, held: held, covered: covered, still: reduceMotion)
                .ignoresSafeArea(edges: [.top, .horizontal])
                .accessibilityLabel("Karta över var du har varit")
            card(trips, kilometers, trip)
                .padding(12)
                .background { GeometryReader { box in Color.clear.onAppear { covered = box.size.height }.onChange(of: box.size.height) { covered = $1 } } }
                .frame(maxWidth: 520)
        }
        .overlay(alignment: .top) { hint }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle("Distans")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { if !isBeta { ToolbarItem(placement: .topBarTrailing) { menu } } }
        .confirmationDialog("Ta bort alla dina vägar?", isPresented: $asksToErase, titleVisibility: .visible) {
            Button("Ta bort", role: .destructive) { routes.eraseAll() }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Kartan töms och kan inte återskapas. Dina kilometer i Apple Hälsa påverkas inte.")
        }
        .onAppear {
            if isBeta { routes.showDemo() }
            routes.show(true)
        }
        .onDisappear { routes.show(false) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in routes.show(true) }
        .task(id: FreshKey(day: day, count: trips.count)) { await findFresh(trips) }
        .sensoryFeedback(.selection, trigger: picked)
        .sensoryFeedback(.selection, trigger: day)
        .sensoryFeedback(trigger: clock.progress >= 1) { _, done in
            done && day == today && kilometers >= Self.goal ? .success : nil
        }
    }

    // MARK: The days

    /// The days with something on the map, and today, from the oldest.
    private var shownDays: [Date] {
        Set(routes.days.filter { !$0.value.isEmpty }.keys).union([today]).sorted()
    }

    /// Walking and running that day, in kilometres: from Apple Hälsa, or else from the map.
    private func walked(_ day: Date) -> Double {
        let entry = health.metricHistory["distance"]?.first { calendar.isDate($0.date, inSameDayAs: day) }?.numericValue
        return entry ?? (routes.days[day] ?? []).filter { $0.mode == .foot }.reduce(0) { $0 + $1.meters } / 1_000
    }

    private func picture(_ trips: [Trip], _ kilometers: Double) -> RouteMap.Picture {
        guard let day else {
            let all = shownDays.flatMap { routes.days[$0] ?? [] }, late = all.suffix(120)
            return RouteMap.Picture(id: "all", trips: Array(late), version: routes.version,
                                    before: { all.dropLast(late.count).filter { $0.mode == .foot }.map { $0.path.map(\.place) } }, isAll: true)
        }
        let days = routes.days
        let before = { days.filter { $0.key < day }.flatMap(\.value).filter { $0.mode == .foot }.map { $0.path.map(\.place) } }
        let isToday = day == today, left = Self.goal - kilometers
        return RouteMap.Picture(id: "\(day.timeIntervalSinceReferenceDate)", trips: trips, version: routes.version, before: before,
                                here: isToday ? routes.here ?? trips.last?.to : trips.last?.to,
                                reach: isToday && left > 0.2 ? left * 1_000 / 2 / Self.detour : nil)
    }

    private struct FreshKey: Equatable { let day: Date?; let count: Int }

    /// The metres walked that day where one had not walked before.
    private func findFresh(_ trips: [Trip]) async {
        guard let day else { return fresh = 0 }
        let before = routes.days.filter { $0.key < day }.flatMap(\.value)
        let found = await Task.detached(priority: .utility) {
            var ground = WalkedGround()
            before.forEach { ground.walk($0) }
            // On the first day everything would be new.
            guard !ground.isEmpty else { return 0.0 }
            var meters = 0.0
            for trip in trips { meters += ground.fresh(trip); ground.walk(trip) }
            return meters
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .smooth) { fresh = found }
    }

    // MARK: The card

    private func card(_ trips: [Trip], _ kilometers: Double, _ trip: Trip?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            headline(kilometers, trip)
            Group {
                if let trip { modes(trip) } else if day == nil { totals } else { road(kilometers) }
            }
            .frame(height: 38)
            if day != nil && !trips.isEmpty {
                TripRow(trips: trips, clock: clock, picked: $picked, held: $held)
            }
            if !routes.isOn && !isBeta {
                start
            } else if shownDays.count > 1 {
                shapes
            }
        }
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(GoalStyle.hairline) }
        .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: picked)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: day)
    }

    private func headline(_ kilometers: Double, _ trip: Trip?) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            if let trip {
                count(trip.meters / 1_000, color: trip.mode.color)
            } else {
                Counting(clock: clock, isStill: held != nil) { count(kilometers * $0, color: GoalStyle.ink) }
            }
            Spacer(minLength: 4)
            Group {
                if let trip {
                    Text("\(Self.clockTime(trip.start))–\(Self.clockTime(trip.end))").foregroundStyle(.secondary)
                } else if let held {
                    Text(Self.clockTime(held)).foregroundStyle(GoalStyle.ink)
                } else if day != nil && fresh >= 100 {
                    Label("\(Self.number(fresh / 1_000)) km nytt", systemImage: "sparkles")
                        .foregroundStyle(BalancePalette.distance)
                        .accessibilityLabel("\(Self.number(fresh / 1_000)) kilometer där du inte har gått förut")
                } else if let day, day != today {
                    Text(Self.name(day)).foregroundStyle(.secondary)
                } else if day == nil {
                    Text("\(shownDays.count) dagar").foregroundStyle(.secondary)
                }
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
        }
        .lineLimit(1)
    }

    private func count(_ kilometers: Double, color: Color) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 5) {
            Text(Self.number(kilometers))
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text("km")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(color)
    }

    /// The way to the goal, with the walker on it and the flag at its end.
    private func road(_ kilometers: Double) -> some View {
        Counting(clock: clock, isStill: held != nil) { drawn in
            let share = min(kilometers * drawn / Self.goal, 1), isThere = kilometers * drawn >= Self.goal
            HStack(spacing: 10) {
                GeometryReader { box in
                    let far = max(box.size.width * share, 30)
                    ZStack(alignment: .leading) {
                        Capsule().fill(BalancePalette.distance.opacity(0.12)).frame(height: 12)
                        Capsule()
                            .fill(LinearGradient(colors: [DailyGoalPage.distance.light, BalancePalette.distance], startPoint: .leading, endPoint: .trailing))
                            .frame(width: far, height: 12)
                        Image(systemName: "figure.walk")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(BalancePalette.distance, in: Circle())
                            .overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }
                            .offset(x: far - 30)
                    }
                    .frame(maxHeight: .infinity)
                }
                HStack(spacing: 4) {
                    Image(systemName: isThere ? "checkmark.circle.fill" : "flag.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: isThere)
                    Text("\(Self.number(Self.goal)) km")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isThere ? BalancePalette.distance : .secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Self.number(kilometers)) av \(Self.number(Self.goal)) kilometer")
    }

    /// The five ways of moving, the trip's own filled in; another one puts it right.
    private func modes(_ trip: Trip) -> some View {
        HStack(spacing: 8) {
            ForEach(TravelMode.allCases) { mode in
                let isOn = trip.mode == mode
                Button {
                    guard !isOn || !trip.isSure else { return }
                    withAnimation(reduceMotion ? nil : .snappy) { routes.correct(trip, to: mode) }
                } label: {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isOn ? .white : mode.color)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(mode.color.opacity(isOn ? 1 : 0.12), in: Capsule())
                        .overlay(alignment: .topTrailing) {
                            if isOn && !trip.isSure {
                                Image(systemName: "questionmark.circle.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(mode.color, .white)
                                    .offset(x: 3, y: -5)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// Alla: the kilometres in each way of moving.
    private var totals: some View {
        let all = shownDays.flatMap { routes.days[$0] ?? [] }
        return HStack(spacing: 8) {
            ForEach(TravelMode.allCases.filter { $0 != .foot }) { mode in
                let kilometers = all.filter { $0.mode == mode }.reduce(0) { $0 + $1.meters } / 1_000
                if kilometers >= 0.1 {
                    HStack(spacing: 5) {
                        Image(systemName: mode.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(mode.color)
                        Text(kilometers.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "sv_SE"))))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(mode.color.opacity(0.10), in: Capsule())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(mode.title): \(Self.number(kilometers)) kilometer")
                }
            }
        }
    }

    // MARK: A shape for every day

    private var shapes: some View {
        HStack(spacing: 8) {
            shape(nil, trips: shownDays.suffix(14).flatMap { routes.days[$0] ?? [] }, title: "Alla")
            Rectangle().fill(GoalStyle.hairline).frame(width: 1, height: 44)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(shownDays, id: \.self) { day in shape(day, trips: routes.days[day] ?? [], title: Self.short(day, calendar: calendar)) }
                }
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.trailing)
        }
        .frame(height: 66)
    }

    private func shape(_ day: Date?, trips: [Trip], title: String) -> some View {
        let isOn = self.day == day
        return Button {
            guard !isOn else { return }
            picked = nil
            self.day = day
        } label: {
            VStack(spacing: 4) {
                RouteShape(trips: trips, isAll: day == nil)
                    .frame(width: 46, height: 46)
                    .background(BalancePalette.distance.opacity(isOn ? 0.14 : 0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(BalancePalette.distance, lineWidth: isOn ? 2 : 0) }
                Text(title)
                    .font(.caption2.weight(isOn ? .bold : .medium))
                    .foregroundStyle(isOn ? AnyShapeStyle(GoalStyle.ink) : AnyShapeStyle(.secondary))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.map { "\(Self.name($0)): \(Self.number(walked($0))) kilometer" } ?? "Alla dagar")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: On and off

    private var start: some View {
        VStack(spacing: 8) {
            Button { withAnimation { routes.turnOn() } } label: {
                Label("Rita min väg", systemImage: "location.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(BalancePalette.distance, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            Label("Sparas bara i din iPhone", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// What keeps the map from being drawn.
    private var obstacle: String? {
        guard routes.isOn, !isBeta else { return nil }
        return switch routes.access {
        case .denied: "Slå på plats"
        case .vague: "Slå på exakt plats"
        case .whileOpen: "Rita även i fickan: tillåt alltid"
        case .always, .unasked: nil
        }
    }

    /// The way to put it right.
    @ViewBuilder
    private var hint: some View {
        if let text = obstacle {
            Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "location.fill")
                    Text(text)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(BalancePalette.distance)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(.white, in: Capsule())
                .overlay { Capsule().strokeBorder(GoalStyle.hairline) }
                .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
    }

    private var menu: some View {
        Menu {
            Toggle(isOn: Binding(get: { routes.isOn }, set: { $0 ? routes.turnOn() : routes.turnOff() })) {
                Label("Rita min väg", systemImage: "location.fill")
            }
            if !routes.days.isEmpty {
                Button(role: .destructive) { asksToErase = true } label: { Label("Ta bort alla vägar", systemImage: "trash") }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Inställningar för kartan")
    }

    // MARK: Words

    private static let swedish = Locale(identifier: "sv_SE")

    static func number(_ value: Double) -> String { DailyGoalPage.distance.format(value) }

    static func clockTime(_ date: Date) -> String { date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(swedish)) }

    /// "ons 23 dec".
    static func name(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(swedish)).replacingOccurrences(of: ".", with: "")
    }

    /// "Idag", "ons" within the week, and otherwise "14/12".
    static func short(_ day: Date, calendar: Calendar) -> String {
        if calendar.isDateInToday(day) { return "Idag" }
        let days = calendar.dateComponents([.day], from: day, to: .now).day ?? 0
        if days < 7 { return day.formatted(.dateTime.weekday(.abbreviated).locale(swedish)).replacingOccurrences(of: ".", with: "") }
        return "\(calendar.component(.day, from: day))/\(calendar.component(.month, from: day))"
    }
}

/// Redraws only its own content while the map draws itself.
private struct Counting<Content: View>: View {
    @ObservedObject var clock: RouteClock
    /// The whole amount, whatever the clock says.
    let isStill: Bool
    @ViewBuilder let content: (Double) -> Content

    var body: some View { content(isStill ? 1 : clock.progress) }
}

/// The day's trips in a row, as wide as they were long in time. A tap picks one; a finger along the row plays the day on
/// the map.
private struct TripRow: View {
    let trips: [Trip]
    @ObservedObject var clock: RouteClock
    @Binding var picked: Trip.ID?
    @Binding var held: Date?

    private static let gap: CGFloat = 5

    /// Where each trip begins and how wide it is. The short ones keep room for their sign when there is any.
    private func layout(_ width: CGFloat) -> [(x: CGFloat, width: CGFloat)] {
        let room = max(width - Self.gap * CGFloat(trips.count - 1), 1), least = min(30, room / CGFloat(trips.count))
        let long = trips.map { max($0.end.timeIntervalSince($0.start), 1) }, whole = long.reduce(0, +)
        let free = room - least * CGFloat(trips.count)
        var x: CGFloat = 0
        return long.map { seconds in
            let own = least + free * seconds / whole
            defer { x += own + Self.gap }
            return (x, own)
        }
    }

    private func time(at x: CGFloat, in places: [(x: CGFloat, width: CGFloat)]) -> Date {
        let index = places.lastIndex { $0.x <= x } ?? 0
        let share = min(max((x - places[index].x) / places[index].width, 0), 1)
        return trips[index].start.addingTimeInterval(trips[index].end.timeIntervalSince(trips[index].start) * share)
    }

    var body: some View {
        GeometryReader { box in
            let places = layout(box.size.width)
            let inside = held.flatMap { time in trips.last { $0.start <= time }?.id }
            ZStack(alignment: .topLeading) {
                ForEach(Array(trips.enumerated()), id: \.element.id) { index, trip in
                    let isQuiet = (picked != nil && picked != trip.id) || (held != nil && inside != trip.id) || clock.progress < Double(index) / Double(trips.count)
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(trip.mode == .foot
                                ? AnyShapeStyle(LinearGradient(colors: [DailyGoalPage.distance.light, BalancePalette.distance], startPoint: .leading, endPoint: .trailing))
                                : AnyShapeStyle(trip.mode.color))
                            .overlay {
                                if places[index].width >= 20 {
                                    Image(systemName: trip.mode.symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if !trip.isSure {
                                    Image(systemName: "questionmark.circle.fill")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(trip.mode.color, .white)
                                        .offset(x: 4, y: -5)
                                }
                            }
                            .frame(height: 30)
                        Text(DistanceView.number(trip.meters / 1_000))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    .frame(width: places[index].width)
                    .opacity(isQuiet ? 0.32 : 1)
                    .offset(x: places[index].x)
                }
                if let held, let index = trips.lastIndex(where: { $0.start <= held }) {
                    let share = held.timeIntervalSince(trips[index].start) / max(trips[index].end.timeIntervalSince(trips[index].start), 1)
                    Capsule()
                        .fill(GoalStyle.ink)
                        .frame(width: 3, height: 40)
                        .offset(x: places[index].x + places[index].width * min(share, 1) - 1.5, y: -5)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { drag in
                        picked = nil
                        held = time(at: drag.location.x, in: places)
                    }
                    .onEnded { _ in held = nil }
            )
            .simultaneousGesture(
                SpatialTapGesture().onEnded { tap in
                    let index = places.lastIndex { $0.x <= tap.location.x } ?? 0
                    picked = picked == trips[index].id ? nil : trips[index].id
                }
            )
            .sensoryFeedback(.selection, trigger: inside)
        }
        .frame(height: 48)
        .accessibilityRepresentation {
            VStack {
                ForEach(trips) { trip in
                    Button("\(trip.mode.title), \(DistanceView.number(trip.meters / 1_000)) kilometer, klockan \(DistanceView.clockTime(trip.start))\(trip.isSure ? "" : ", osäkert")") {
                        picked = picked == trip.id ? nil : trip.id
                    }
                    .accessibilityAddTraits(picked == trip.id ? .isSelected : [])
                }
            }
        }
    }
}

/// A day's walks as a small drawing; the rides only when nothing was walked.
private struct RouteShape: View {
    let trips: [Trip]
    var isAll = false

    var body: some View {
        Canvas { context, size in
            let walks = trips.filter { $0.mode == .foot }, shown = walks.isEmpty ? trips : walks
            let places = shown.flatMap { $0.path.map(\.place) }
            guard let first = places.first else { return }
            // Metres from the first place, then as large as fits.
            let offsets = places.map { first.offset(to: $0) }
            let left = offsets.map(\.x).min()!, right = offsets.map(\.x).max()!, low = offsets.map(\.y).min()!, high = offsets.map(\.y).max()!
            let room = min(size.width, size.height) - 14, scale = room / max(right - left, high - low, 200)
            func point(_ place: Place) -> CGPoint {
                let at = first.offset(to: place)
                return CGPoint(x: size.width / 2 + (at.x - (left + right) / 2) * scale, y: size.height / 2 - (at.y - (low + high) / 2) * scale)
            }
            for trip in shown {
                var path = Path()
                path.addLines(trip.path.map { point($0.place) })
                context.stroke(path, with: .color(trip.mode.color.opacity(isAll ? 0.45 : 1)), style: StrokeStyle(lineWidth: isAll ? 1.3 : 2, lineCap: .round, lineJoin: .round))
            }
        }
        .overlay {
            if trips.isEmpty {
                Image(systemName: "figure.walk").font(.system(size: 14, weight: .semibold)).foregroundStyle(BalancePalette.distance.opacity(0.45))
            }
        }
    }
}
