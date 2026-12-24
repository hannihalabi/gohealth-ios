import SwiftUI

/**
 First on Sömn: one night. The sleeping head with the night's stages on it and the score in its corner, the night's chart
 below it, and the body's values during the night. The night plays itself once when the page opens: the chart fills from
 falling asleep to waking while the brain goes from stage to stage. The button plays it again, and a finger along the
 chart shows any moment.
 */
struct SleepNightView<Gauge: View>: View {
    let night: SleepNight
    /// The watch's pulse during the night, newest first.
    let pulse: [PulseSample]
    let vitals: [SleepVital]
    @ViewBuilder let gauge: Gauge

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected: SleepPart?
    /// When the night began to play; nil when it is not playing.
    @State private var started: Date?
    /// The moment under the finger, 0 to 1.
    @State private var scrub: Double?
    @State private var hasPlayed = false

    private var scene: SleepScene {
        if let scrub { return .moment(scrub) }
        return started.map { .playing(since: $0) } ?? .overview
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                SleepHologram(night: night, values: values, scene: scene, selected: $selected)
                gauge
                    .padding(.trailing, 4)
            }
            .frame(height: 262)
            .padding(.horizontal, -6)
            .padding(.top, -4)
            if let part = selected {
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(SleepPalette.color(part.stage)).frame(width: 8, height: 8).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(part.stage.title) · \(part.organ)")
                            .font(.footnote.weight(.semibold))
                        Text(part.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                .transition(.opacity)
            }
            NightChart(night: night, pulse: pulse, scene: scene, highlighted: selected?.stage,
                       scrub: { moment in
                           if moment != nil { started = nil; selected = nil }
                           scrub = moment
                       },
                       play: { toggle() })
            if !vitals.isEmpty { vitalsRow }
        }
        .animation(.easeInOut(duration: 0.25), value: selected)
        .task {
            // Once, when the page has come in.
            guard !hasPlayed, !reduceMotion, night.hasStages else { return }
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, scrub == nil, selected == nil, started == nil else { return }
            hasPlayed = true
            started = .now
        }
        .task(id: started) {
            guard started != nil else { return }
            try? await Task.sleep(for: .seconds(SleepPlay.duration + 0.5))
            if !Task.isCancelled { started = nil }
        }
        .onChange(of: selected) { _, part in if part != nil { started = nil } }
        .onChange(of: night.wakeDay) { started = nil; scrub = nil }
    }

    private func toggle() {
        hasPlayed = true
        selected = nil
        started = started == nil ? .now : nil
    }

    /// Each stage's time and its share of the night, from falling asleep to waking.
    private var values: [SleepPart: String] {
        guard night.hasStages else { return [:] }
        let whole = max(night.end.timeIntervalSince(night.start), 1)
        return Dictionary(uniqueKeysWithValues: SleepPart.allCases.map { part in
            let time = part.stage == .awake ? night.awake : night.duration(part.stage)
            return (part, "\(SleepNights.duration(time)) · \(Int((time / whole * 100).rounded())) %")
        })
    }

    private var vitalsRow: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top),
                                 count: typeSize.isAccessibilitySize ? 2 : vitals.count), spacing: 10) {
            ForEach(vitals) { vital in
                VStack(spacing: 2) {
                    Image(systemName: vital.symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(vital.color)
                        .frame(height: 14)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(vital.value)
                            .font(.footnote.weight(.semibold))
                        Text(vital.unit)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                    Text(vital.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 10)
        .overlay(alignment: .top) { Rectangle().fill(GoalStyle.hairline).frame(height: 1) }
    }
}

/// A value the body had during the night.
struct SleepVital: Identifiable {
    let title: String
    let value: String
    let unit: String
    let symbol: String
    let color: Color
    var id: String { title }
}

// MARK: - The night's chart

/**
 The night from falling asleep to waking, a lane for each stage, joined where one goes over in the next. What is still to
 come is faint while the night plays or a finger is on it, and the line under it says the time, the stage and the pulse.
 A drag along the chart moves in time; one up or down scrolls the page.
 */
private struct NightChart: View {
    let night: SleepNight
    let pulse: [PulseSample]
    let scene: SleepScene
    /// The stage whose label is chosen in the hologram; the others step back.
    let highlighted: SleepStage?
    let scrub: (Double?) -> Void
    let play: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 1
    /// Whether the finger moves along the chart (true) or scrolls (false); nil before it has moved.
    @State private var follows: Bool?

    private static var gutter: CGFloat { 38 }
    private static var lane: CGFloat { 21 }

    private var lanes: [SleepStage] { night.hasStages ? [.awake, .rem, .light, .deep] : [.awake, .unspecified] }
    private var isPlaying: Bool { if case .playing = scene { true } else { false } }

    var body: some View {
        let timeline = night.timeline, lanes = lanes
        VStack(spacing: 4) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPlaying)) { tick in
                let moment = scene.moment(at: tick.date)
                Canvas { context, size in draw(context, size, timeline, lanes, moment) }
            }
            .frame(height: Self.lane * CGFloat(lanes.count) + 4)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { drag in
                        if follows == nil { follows = abs(drag.translation.width) > abs(drag.translation.height) }
                        guard follows == true else { return }
                        scrub(min(max((drag.location.x - Self.gutter) / max(width - Self.gutter, 1), 0), 1))
                    }
                    .onEnded { _ in
                        follows = nil
                        scrub(nil)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(spoken)
            footer(timeline)
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ timeline: [SleepSegment], _ lanes: [SleepStage], _ moment: Double?) {
        let area = CGRect(x: Self.gutter, y: 2, width: size.width - Self.gutter, height: size.height - 4)
        let whole = max(night.end.timeIntervalSince(night.start), 1)
        func x(_ date: Date) -> CGFloat { area.minX + area.width * CGFloat(min(max(date.timeIntervalSince(night.start) / whole, 0), 1)) }
        func lane(_ stage: SleepStage) -> Int { lanes.firstIndex(of: stage) ?? lanes.count - 1 }
        func middle(_ lane: Int) -> CGFloat { area.minY + (CGFloat(lane) + 0.5) * Self.lane }
        func strength(_ lane: Int) -> Double { highlighted == nil || lanes[lane] == highlighted ? 1 : 0.18 }

        for (index, stage) in lanes.enumerated() {
            var line = Path()
            line.move(to: CGPoint(x: area.minX, y: middle(index)))
            line.addLine(to: CGPoint(x: area.maxX, y: middle(index)))
            context.stroke(line, with: .color(GoalStyle.ink.opacity(0.10)), style: StrokeStyle(lineWidth: 1, dash: [1, 4]))
            context.draw(Text(stage.title).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(SleepPalette.color(stage).opacity(strength(index))),
                         at: CGPoint(x: 0, y: middle(index)), anchor: .leading)
        }

        func drawNight(_ context: GraphicsContext) {
            // Where one stage goes over in the next.
            for (from, to) in zip(timeline, timeline.dropFirst()) {
                let (a, b) = (lane(from.stage), lane(to.stage))
                guard a != b else { continue }
                var path = Path()
                path.move(to: CGPoint(x: x(to.start), y: middle(a)))
                path.addLine(to: CGPoint(x: x(to.start), y: middle(b)))
                let colors = [SleepPalette.color(lanes[a]).opacity(0.5 * strength(a)), SleepPalette.color(lanes[b]).opacity(0.5 * strength(b))]
                context.stroke(path, with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: middle(a)), endPoint: CGPoint(x: 0, y: middle(b))),
                               lineWidth: 1.5)
            }
            for segment in timeline {
                let row = lane(segment.stage), height: CGFloat = 13
                let left = x(segment.start), wide = max(x(segment.end) - left, 3)
                let bar = CGRect(x: min(left, area.maxX - wide), y: middle(row) - height / 2, width: wide, height: height)
                let color = SleepPalette.color(lanes[row])
                context.fill(Path(roundedRect: bar, cornerRadius: min(4, wide / 2), style: .continuous),
                             with: .linearGradient(Gradient(colors: [color.opacity(strength(row)), color.opacity(0.72 * strength(row))]),
                                                   startPoint: CGPoint(x: 0, y: bar.minY), endPoint: CGPoint(x: 0, y: bar.maxY)))
            }
        }

        guard let moment else { return drawNight(context) }
        let head = area.minX + area.width * CGFloat(moment)
        var ahead = context
        ahead.opacity = 0.2
        ahead.clip(to: Path(CGRect(x: head, y: 0, width: size.width - head, height: size.height)))
        drawNight(ahead)
        var past = context
        past.clip(to: Path(CGRect(x: 0, y: 0, width: head, height: size.height)))
        drawNight(past)
        guard let stage = SleepPlay.stage(timeline, at: moment) else { return }
        let point = CGPoint(x: head, y: middle(lane(stage))), color = SleepPalette.color(lanes[lane(stage)])
        var line = Path()
        line.move(to: CGPoint(x: head, y: 0))
        line.addLine(to: CGPoint(x: head, y: size.height))
        context.stroke(line, with: .color(GoalStyle.ink.opacity(0.35)), lineWidth: 1)
        HologramLabel.glow(at: point, radius: 15, color: color, strength: 0.5, context: context)
        context.fill(Path(ellipseIn: CGRect(x: point.x - 5.5, y: point.y - 5.5, width: 11, height: 11)), with: .color(.white))
        context.fill(Path(ellipseIn: CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)), with: .color(color))
    }

    /// Falling asleep to the left, waking to the right, and between them the button or the moment.
    private func footer(_ timeline: [SleepSegment]) -> some View {
        ZStack {
            HStack {
                Text(Self.clock(night.start))
                Spacer()
                Text(Self.clock(night.end))
            }
            .padding(.leading, Self.gutter)
            Button(action: play) {
                Group {
                    if scene == .overview {
                        Label("Spela natten", systemImage: "play.fill")
                            .foregroundStyle(GoalStyle.ink)
                    } else {
                        TimelineView(.animation(minimumInterval: 1.0 / 10, paused: !isPlaying)) { tick in
                            let moment = scene.moment(at: tick.date) ?? 0
                            HStack(spacing: 5) {
                                if isPlaying { Image(systemName: "stop.fill").font(.system(size: 8)) }
                                Text(caption(timeline, moment))
                            }
                            .foregroundStyle(SleepPlay.stage(timeline, at: moment).map { SleepPalette.color($0) } ?? GoalStyle.ink)
                        }
                    }
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 28)
                .background(GoalStyle.page, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.leading, Self.gutter)
            .opacity(night.hasStages && !(reduceMotion && scene == .overview) ? 1 : 0)
            .accessibilityLabel(isPlaying ? "Stoppa" : "Spela natten")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    /// "02:14 · REM · 54 slag/min"
    private func caption(_ timeline: [SleepSegment], _ moment: Double) -> String {
        let time = night.start.addingTimeInterval(night.end.timeIntervalSince(night.start) * moment)
        // Within ten minutes, as the watch measures now and then at night.
        let near = pulse.min { abs($0.date.timeIntervalSince(time)) < abs($1.date.timeIntervalSince(time)) }
            .flatMap { abs($0.date.timeIntervalSince(time)) <= 600 ? $0 : nil }
        return [Self.clock(time), SleepPlay.stage(timeline, at: moment)?.title, near.map { "\(Int($0.bpm.rounded())) slag/min" }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var spoken: String {
        let stages = night.hasStages
            ? [SleepStage.deep, .light, .rem].map { "\($0.title) \(SleepNights.duration(night.duration($0)))" }
            : ["Sömn \(SleepNights.duration(night.asleep))"]
        return "Natten från \(Self.clock(night.start)) till \(Self.clock(night.end)): "
            + (stages + ["vaken \(SleepNights.duration(night.awake))"]).joined(separator: ", ")
    }

    static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "sv_SE")))
    }
}
