import SwiftUI

/**
 Leme, who answers questions in the app: LemePortrait's drawing with small, slow movements. Leme breathes and looks
 around, looks up while thinking and moves the mouth while the answer is written out. The movements are kept small on
 purpose: no waving and no winking.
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
        let time = date.timeIntervalSince(start), into = date.timeIntervalSince(changed) / 0.7
        let pose = LemePose(mood: mood, time: time)
        guard into < 1 else { return pose }
        let t = CGFloat(max(into, 0))
        return LemePose(mood: before, time: time).mix(pose, t * t * (3 - 2 * t))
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
                LemeLayer(part: .body).scaleEffect(x: 1, y: 1 + pose.breath * 0.006, anchor: .bottom)
                LemeLayer(part: .head).modifier(HeadMove(pose: pose, depth: 0))
                Canvas { context, size in LemePortrait.liveFace(pose, in: size, context: context) }.modifier(HeadMove(pose: pose, depth: 1))
                LemeLayer(part: .nose).modifier(HeadMove(pose: pose, depth: 1.4))
                LemeLayer(part: .hairLeft).rotationEffect(.degrees(pose.sway), anchor: UnitPoint(x: 0.23, y: 0.44)).modifier(HeadMove(pose: pose, depth: 0.2))
                LemeLayer(part: .hairRight).rotationEffect(.degrees(pose.sway * 0.8), anchor: UnitPoint(x: 0.77, y: 0.42)).modifier(HeadMove(pose: pose, depth: 0.2))
                LemeLayer(part: .band).modifier(HeadMove(pose: pose, depth: 0))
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
    /// How open the mouth is, and half its width.
    var mouth: CGFloat = 12
    var smile: CGFloat = 33
    /// One corner of the mouth higher than the other.
    var smirk: CGFloat = 0
    /// Where the eyes look and the head turns, -1 to 1 each way.
    var look = CGPoint.zero
    var turn = CGPoint.zero
    /// In degrees.
    var tilt: CGFloat = -2
    var bob: CGFloat = 0
    var brow: CGFloat = 0
    var breath: CGFloat = 0
    /// The curls, in degrees.
    var sway: CGFloat = 0
    /// The stars around the head.
    var sparks: CGFloat = 0

    init(mood: LemeAvatar.Mood, time: Double) {
        self.time = time
        func swing(_ speed: Double, _ shift: Double = 0) -> CGFloat { CGFloat(sin(time * speed + shift)) }
        breath = swing(1.2)
        bob = swing(1.2, 0.5) * 0.6
        sway = swing(0.8, -0.7) * 0.5
        switch mood {
        case .calm:
            // A glance to the side now and then, and the head follows a little.
            let glance = Self.pulse(time, every: 14, at: 8, for: 2.6)
            look = CGPoint(x: glance * 0.45, y: 0)
            turn = CGPoint(x: swing(0.4) * 0.15 + glance * 0.2, y: swing(0.5) * 0.1)
            tilt = -2 + swing(0.4) * 0.7
        case .thinking:
            look = CGPoint(x: 0.4 + swing(0.6) * 0.1, y: -0.6)
            turn = CGPoint(x: 0.3, y: -0.3)
            tilt = 0.8 + swing(0.6) * 0.4
            mouth = 0
            smile = 21
            smirk = 0.3
            brow = 0.35
            sparks = 1
        case .talking:
            let open = abs(sin(time * 7.1)) * 0.6 + abs(sin(time * 4.3 + 1)) * 0.4
            mouth = 7 + CGFloat(open) * 6
            smile = 31 - CGFloat(open) * 1.5
            turn = CGPoint(x: swing(0.8) * 0.2, y: swing(1.1) * 0.12)
            tilt = -1.5 + swing(0.8) * 0.8
        }
    }

    /// 0, and for a while 1, with soft ends; again and again.
    private static func pulse(_ time: Double, every: Double, at: Double, for length: Double) -> CGFloat {
        let into = time.truncatingRemainder(dividingBy: every) - at
        guard into > 0, into < length else { return 0 }
        let t = CGFloat(min(min(into, length - into) / 0.6, 1))
        return t * t * (3 - 2 * t)
    }

    func mix(_ other: LemePose, _ t: CGFloat) -> LemePose {
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
        var pose = other
        pose.mouth = between(mouth, other.mouth)
        pose.smile = between(smile, other.smile)
        pose.smirk = between(smirk, other.smirk)
        pose.look = CGPoint(x: between(look.x, other.look.x), y: between(look.y, other.look.y))
        pose.turn = CGPoint(x: between(turn.x, other.turn.x), y: between(turn.y, other.turn.y))
        pose.tilt = between(tilt, other.tilt)
        pose.bob = between(bob, other.bob)
        pose.brow = between(brow, other.brow)
        pose.sway = between(sway, other.sway)
        pose.sparks = between(sparks, other.sparks)
        return pose
    }
}
