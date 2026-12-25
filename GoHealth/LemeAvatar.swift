import SwiftUI

/**
 Leme, who answers questions in the app: LemePortrait's drawing, brought to life. Leme breathes, blinks, looks around and
 turns the head, the curls follow a little after, and now and then the hand waves. A tap makes Leme wave and wink. Leme
 looks up while thinking and moves the mouth and the hands while the answer is written out.
 */
struct LemeAvatar: View {
    enum Mood { case calm, thinking, talking }

    var mood = Mood.calm
    var size: CGFloat = 160
    /// A moment to stand still at, for a picture.
    var held: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var start = Date.now
    @State private var before = Mood.calm
    @State private var changed = Date.distantPast
    @State private var tapped = Date.distantPast
    /// The parts are drawn beside the main thread; Leme fades in when they have had the time.
    @State private var isDrawn = false

    /// Everything is drawn once at this size and scaled, so that only the face is drawn anew while Leme moves.
    private static let drawn: CGFloat = 220

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !isVisible)) { timeline in
            portrait(pose(at: timeline.date))
        }
        .frame(width: Self.drawn, height: Self.drawn)
        .scaleEffect(size / Self.drawn)
        .frame(width: size, height: size)
        .opacity(isDrawn || held != nil ? 1 : 0.01)
        .contentShape(Circle())
        .onTapGesture { tapped = .now }
        .sensoryFeedback(.impact(weight: .light), trigger: tapped)
        .onAppear { withAnimation(.easeOut(duration: 0.3).delay(0.15)) { isDrawn = true } }
        .onScreen($isVisible)
        .onChange(of: mood) { old, _ in
            before = old
            changed = .now
        }
        .accessibilityElement()
        .accessibilityLabel(mood == .thinking ? "Leme tänker" : "Leme")
        .accessibilityAddTraits(.isImage)
    }

    /// Eases from one mood to the next, so that nothing jumps.
    private func pose(at date: Date) -> LemePose {
        if let held { return LemePose(mood: mood, time: held) }
        if reduceMotion { return LemePose(mood: mood, time: 0) }
        let time = date.timeIntervalSince(start), into = date.timeIntervalSince(changed) / 0.45
        var pose = LemePose(mood: mood, time: time)
        if into < 1 {
            let t = CGFloat(max(into, 0))
            pose = LemePose(mood: before, time: time).mix(pose, t * t * (3 - 2 * t))
        }
        pose.greet(date.timeIntervalSince(tapped))
        return pose
    }

    private func portrait(_ pose: LemePose) -> some View {
        ZStack {
            LemeLayer(part: .backdrop)
            Canvas { context, size in
                var context = context
                context.scaleBy(x: size.width / 400, y: size.height / 400)
                LemePortrait.sparks(context, time: pose.time, strength: pose.sparks)
            }
            ZStack {
                LemeLayer(part: .hairBehind).modifier(HeadMove(pose: pose, depth: -0.5))
                LemeLayer(part: .body).scaleEffect(x: 1, y: 1 + pose.breath * 0.012, anchor: .bottom)
                LemeLayer(part: .head).modifier(HeadMove(pose: pose, depth: 0))
                Canvas { context, size in LemePortrait.liveFace(pose, in: size, context: context) }.modifier(HeadMove(pose: pose, depth: 1))
                LemeLayer(part: .nose).modifier(HeadMove(pose: pose, depth: 1.4))
                LemeLayer(part: .hairLeft).rotationEffect(.degrees(pose.sway), anchor: UnitPoint(x: 0.23, y: 0.44)).modifier(HeadMove(pose: pose, depth: 0.2))
                LemeLayer(part: .hairRight).rotationEffect(.degrees(pose.sway * 0.8), anchor: UnitPoint(x: 0.77, y: 0.42)).modifier(HeadMove(pose: pose, depth: 0.2))
                LemeLayer(part: .band).modifier(HeadMove(pose: pose, depth: 0))
                LemeLayer(part: .cup).rotationEffect(.degrees(pose.cup), anchor: UnitPoint(x: 0.12, y: 1.05)).offset(y: Self.drawn * pose.cupLift)
                LemeLayer(part: .hand).rotationEffect(.degrees(pose.wave), anchor: UnitPoint(x: 0.80, y: 1.08)).offset(y: Self.drawn * pose.handDrop)
            }
            .mask(LemeFrame())
        }
    }
}

/// The disc behind Leme, open at the top so that the hair reaches above it.
private struct LemeFrame: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 400, disc = LemePortrait.disc
        var path = Path(ellipseIn: CGRect(x: disc.minX * scale, y: disc.minY * scale, width: disc.width * scale, height: disc.height * scale))
        path.addRect(CGRect(x: disc.minX * scale, y: -20 * scale, width: disc.width * scale, height: (disc.midY + 20) * scale))
        return path
    }
}

/// A part of the portrait that never changes.
private struct LemeLayer: View, Equatable {
    let part: LemePortrait.Part

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in LemePortrait.draw(part, in: size, context: context) }
    }
}

/// The head leans and bobs from the neck. When it turns, what is nearer moves further, which gives the drawing depth.
private struct HeadMove: ViewModifier {
    let pose: LemePose
    let depth: CGFloat

    func body(content: Content) -> some View {
        GeometryReader { space in
            let unit = space.size.width / 400
            content
                .offset(x: pose.turn.x * 9 * depth * unit, y: (pose.turn.y * 6 * depth + pose.bob) * unit)
                .rotationEffect(.degrees(pose.tilt), anchor: UnitPoint(x: 0.5, y: 0.74))
        }
    }
}

/// What Leme does at a moment.
struct LemePose {
    var time: Double
    /// 1 is closed.
    var blink: CGFloat = 0
    /// The same for one eye alone.
    var wink: CGFloat = 0
    /// How open the mouth is, and half its width.
    var mouth: CGFloat = 12
    var smile: CGFloat = 33
    /// One corner of the mouth higher than the other.
    var smirk: CGFloat = 0
    /// Where the eyes look and the head turns, -1 to 1 each way.
    var look = CGPoint.zero
    var turn = CGPoint.zero
    var tilt: CGFloat = -3
    var bob: CGFloat = 0
    var brow: CGFloat = 0
    var breath: CGFloat = 0
    /// The curls and the arms, in degrees.
    var sway: CGFloat = 0
    var wave: CGFloat = 0
    var cup: CGFloat = 0
    /// How far the hands are lowered or raised, in parts of the picture.
    var handDrop: CGFloat = 0
    var cupLift: CGFloat = 0
    var sparks: CGFloat = 0

    init(mood: LemeAvatar.Mood, time: Double) {
        self.time = time
        func swing(_ speed: Double, _ shift: Double = 0) -> CGFloat { CGFloat(sin(time * speed + shift)) }
        // A blink every four seconds or so, now and then two in a row.
        let phase = time.truncatingRemainder(dividingBy: 9.2)
        for moment in [2.6, 6.9, 7.25] {
            let distance = abs(phase - moment)
            if distance < 0.10 { blink = max(blink, 1 - CGFloat(distance / 0.10)) }
        }
        breath = swing(1.5)
        bob = swing(1.5, 0.5) * 1.6
        sway = swing(1.1, -0.7) * 1.8
        cup = swing(1.1, 0.4) * 1.4
        switch mood {
        case .calm:
            // A glance to the side now and then, and the head follows.
            let glance = Self.pulse(time, every: 11, at: 7.6, for: 1.9)
            look = CGPoint(x: glance * 0.8, y: glance * -0.15)
            turn = CGPoint(x: swing(0.5) * 0.35 + glance * 0.7, y: swing(0.7) * 0.25)
            tilt = -3 + swing(0.6) * 2.4 + glance * 2.5
            mouth = 12 + swing(0.9) * 0.8
            wave = swing(1.1) * 1.6
            // Hello: at the start, and then every so often.
            greet(time.truncatingRemainder(dividingBy: 13) - 0.6)
        case .thinking:
            look = CGPoint(x: 0.55 + swing(0.9) * 0.2, y: -0.85)
            turn = CGPoint(x: 0.7 + swing(0.8) * 0.2, y: -0.7)
            tilt = 4.5 + swing(1.1) * 1.4
            mouth = 0
            smile = 17
            smirk = 0.8
            brow = 0.8
            wave = 6
            handDrop = 0.34
            sparks = 1
        case .talking:
            let open = abs(sin(time * 8.3)) * 0.6 + abs(sin(time * 5.1 + 1)) * 0.4
            mouth = 7 + CGFloat(open) * 11
            smile = 31 - CGFloat(open) * 3
            turn = CGPoint(x: swing(1.3) * 0.7, y: swing(2.1) * 0.4)
            tilt = -2 + swing(1.7) * 3.2
            brow = max(swing(1.9, 0.6), 0) * 0.5
            wave = swing(2.6) * 5
            cup = swing(2.0, 1) * 2
            sway = swing(1.7, -0.7) * 2.6
        }
    }

    /// Waves and winks, `since` seconds after it began.
    mutating func greet(_ since: Double) {
        guard since > 0, since < 1.9 else { return }
        let hello = Self.pulse(since, every: 2, at: 0, for: 1.9)
        wave += hello * CGFloat(sin(since * 10)) * 10
        handDrop *= 1 - hello
        brow = max(brow, hello * 0.5)
        tilt += hello * 2
        wink = max(wink, CGFloat(max(1 - abs(since - 0.75) / 0.2, 0)))
    }

    /// 0, and for a while 1, with soft ends; again and again.
    private static func pulse(_ time: Double, every: Double, at: Double, for length: Double) -> CGFloat {
        let into = time.truncatingRemainder(dividingBy: every) - at
        guard into > 0, into < length else { return 0 }
        let edge = min(into, length - into) / 0.35
        let t = CGFloat(min(edge, 1))
        return t * t * (3 - 2 * t)
    }

    func mix(_ other: LemePose, _ t: CGFloat) -> LemePose {
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
        var pose = other
        pose.blink = between(blink, other.blink)
        pose.wink = between(wink, other.wink)
        pose.mouth = between(mouth, other.mouth)
        pose.smile = between(smile, other.smile)
        pose.smirk = between(smirk, other.smirk)
        pose.look = CGPoint(x: between(look.x, other.look.x), y: between(look.y, other.look.y))
        pose.turn = CGPoint(x: between(turn.x, other.turn.x), y: between(turn.y, other.turn.y))
        pose.tilt = between(tilt, other.tilt)
        pose.bob = between(bob, other.bob)
        pose.brow = between(brow, other.brow)
        pose.sway = between(sway, other.sway)
        pose.wave = between(wave, other.wave)
        pose.cup = between(cup, other.cup)
        pose.handDrop = between(handDrop, other.handDrop)
        pose.sparks = between(sparks, other.sparks)
        return pose
    }
}
