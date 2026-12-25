import SwiftUI

/**
 Leme, who answers questions in the app: a drawn face with long honey-blonde curls, a black headband and a lavender top.
 Everything is drawn in code on a 200-point square, so it is sharp at any size. Leme blinks, looks around, looks up while
 thinking and moves the mouth while the answer is written out.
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

    /// Everything is drawn once at this size and scaled, so that only the face is drawn anew while Leme moves.
    private static let drawn: CGFloat = 168

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !isVisible)) { timeline in
            let face = LemeFace(mood: mood, time: held ?? (reduceMotion ? 0 : timeline.date.timeIntervalSince(start)))
            ZStack {
                LemeLayer(part: .backdrop)
                LemeLayer(part: .behind).modifier(LemeHeadMove(face: face, size: Self.drawn))
                LemeLayer(part: .body)
                Canvas { context, canvas in LemePortrait.draw(.face, face, in: canvas, context: context) }
                    .modifier(LemeHeadMove(face: face, size: Self.drawn))
                LemeLayer(part: .front).modifier(LemeHeadMove(face: face, size: Self.drawn))
            }
        }
        .frame(width: Self.drawn, height: Self.drawn)
        .clipShape(Circle())
        .scaleEffect(size / Self.drawn)
        .frame(width: size, height: size)
        .onScreen($isVisible)
        .accessibilityElement()
        .accessibilityLabel(mood == .thinking ? "Leme tänker" : "Leme")
        .accessibilityAddTraits(.isImage)
    }
}

/// A part of the portrait that never changes.
private struct LemeLayer: View, Equatable {
    let part: LemePortrait.Part

    var body: some View {
        Canvas { context, canvas in LemePortrait.draw(part, LemeFace(mood: .calm, time: 0), in: canvas, context: context) }
    }
}

/// The head leans and bobs from the neck, hair and all.
private struct LemeHeadMove: ViewModifier {
    let face: LemeFace
    let size: CGFloat

    func body(content: Content) -> some View {
        content
            .rotationEffect(.radians(face.tilt), anchor: LemePortrait.pivot)
            .offset(y: face.bob * LemePortrait.zoom * size / 200)
    }
}

/// What the face does at a moment.
struct LemeFace {
    /// 1 is closed.
    var blink: CGFloat = 0
    /// How open the mouth is while talking, 0 to 1.
    var mouth: CGFloat = 0
    /// Where the eyes look, -1 to 1 each way.
    var look = CGPoint.zero
    var tilt: CGFloat = -0.05
    var bob: CGFloat = 0
    var isThinking = false

    init(mood: LemeAvatar.Mood, time: Double) {
        // A blink every four seconds or so, now and then two in a row.
        let phase = time.truncatingRemainder(dividingBy: 9.2)
        for moment in [2.6, 6.9, 7.25] {
            let distance = abs(phase - moment)
            if distance < 0.09 { blink = max(blink, 1 - CGFloat(distance / 0.09)) }
        }
        bob = CGFloat(sin(time * 1.3)) * 0.9
        switch mood {
        case .calm:
            // A glance to the side now and then.
            let glance = time.truncatingRemainder(dividingBy: 11)
            look.x = glance > 8 && glance < 9.4 ? 0.55 : 0
            tilt = -0.05 + CGFloat(sin(time * 0.6)) * 0.018
        case .thinking:
            isThinking = true
            look = CGPoint(x: 0.5 + sin(time * 0.9) * 0.2, y: -0.75)
            tilt = 0.045 + CGFloat(sin(time * 1.1)) * 0.02
        case .talking:
            let open = abs(sin(time * 9.1)) * 0.6 + abs(sin(time * 5.3 + 1)) * 0.4
            mouth = CGFloat(open)
            tilt = -0.04 + CGFloat(sin(time * 1.9)) * 0.03
        }
    }
}

enum LemePortrait {
    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    private static let skin = rgb(0.87, 0.64, 0.49), light = rgb(0.95, 0.76, 0.61), shade = rgb(0.72, 0.47, 0.34)
    private static let root = rgb(0.34, 0.24, 0.17), honey = rgb(0.71, 0.51, 0.29), blonde = rgb(0.90, 0.73, 0.47)
    private static let band = rgb(0.10, 0.10, 0.12), top = rgb(0.67, 0.66, 0.90), topShade = rgb(0.55, 0.54, 0.80)

    /// From the back to the front. The head's parts are drawn upright; LemeHeadMove leans them.
    enum Part: CaseIterable { case backdrop, behind, body, face, front }

    /// A little closer than the drawing, with the face in the middle.
    static let zoom: CGFloat = 1.13
    /// Where the head turns, at the neck.
    static let pivot = UnitPoint(x: 0.5, y: (96 + (140 - 98) * zoom) / 200)

    static func draw(_ part: Part, _ face: LemeFace, in size: CGSize, context: GraphicsContext) {
        if part == .backdrop {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [rgb(0.95, 0.93, 0.99), rgb(0.86, 0.84, 0.96)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            return
        }
        var context = context
        let scale = min(size.width, size.height) / 200
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 100, y: 96)
        context.scaleBy(x: zoom, y: zoom)
        context.translateBy(x: -100, y: -98)
        switch part {
        case .backdrop: break
        case .behind: backHair(context)
        case .body: body(context)
        case .face:
            neck(context)
            ears(context)
            self.face(face, context)
        case .front:
            hairline(context)
            headband(context)
            frontHair(context)
        }
    }

    // MARK: Hair

    /// A lock of curls: a ribbon that swings from side to side on its way down.
    private struct Lock {
        let from: CGPoint
        let to: CGPoint
        /// How far it bows out on the way.
        let bow: CGFloat
        let width: CGFloat
        let waves: Double
        let phase: Double

        func path() -> Path {
            var left: [CGPoint] = [], right: [CGPoint] = []
            let dx = to.x - from.x, dy = to.y - from.y
            let length = max(hypot(dx, dy), 1)
            let normal = CGPoint(x: -dy / length, y: dx / length)
            for step in 0...40 {
                let t = CGFloat(step) / 40
                let swing = CGFloat(sin(Double(t) * waves * 2 * .pi + phase)) * (1.2 + 3.4 * t) + bow * sin(t * .pi)
                let x = from.x + dx * t + normal.x * swing, y = from.y + dy * t + normal.y * swing
                // Widest in the middle, narrow at the root and pointed at the end.
                let half = width / 2 * (0.55 + 0.75 * sin(min(t * 1.15, 1) * .pi * 0.75)) * (t > 0.82 ? max((1 - t) / 0.18, 0.08) : min(0.25 + t / 0.16, 1))
                left.append(CGPoint(x: x + normal.x * half, y: y + normal.y * half))
                right.append(CGPoint(x: x - normal.x * half, y: y - normal.y * half))
            }
            var path = Path()
            path.addLines(left + right.reversed())
            path.closeSubpath()
            return path
        }

        /// A line of light along the middle.
        func shine(_ offset: CGFloat) -> Path {
            Path { path in
                let dx = to.x - from.x, dy = to.y - from.y
                let length = max(hypot(dx, dy), 1)
                let normal = CGPoint(x: -dy / length, y: dx / length)
                for step in 3...34 {
                    let t = CGFloat(step) / 40
                    let swing = CGFloat(sin(Double(t) * waves * 2 * .pi + phase)) * (1.2 + 3.4 * t) + bow * sin(t * .pi) + offset * width
                    let point = CGPoint(x: from.x + dx * t + normal.x * swing, y: from.y + dy * t + normal.y * swing)
                    if step == 3 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
        }
    }

    private static func draw(_ locks: [Lock], in context: GraphicsContext, dim: Double = 0) {
        for (index, lock) in locks.enumerated() {
            let tone = Double((index * 7) % 5) / 5
            let low = blend(honey, blonde, 0.25 + tone * 0.6), high = blend(root, honey, 0.25 + tone * 0.35)
            context.fill(lock.path(), with: .linearGradient(
                Gradient(stops: [.init(color: high, location: 0), .init(color: blend(honey, blonde, tone * 0.4), location: 0.35), .init(color: low, location: 1)]),
                startPoint: lock.from, endPoint: lock.to))
            context.stroke(lock.path(), with: .color(root.opacity(0.28)), lineWidth: 0.5)
            context.stroke(lock.shine(-0.12), with: .color(rgb(0.98, 0.87, 0.66).opacity(0.55)), lineWidth: 0.8)
            context.stroke(lock.shine(0.2), with: .color(root.opacity(0.22)), lineWidth: 0.6)
            if dim > 0 { context.fill(lock.path(), with: .color(root.opacity(dim))) }
        }
    }

    private static func blend(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let parts: (Color) -> (Double, Double, Double) = { color in
            let c = color.resolve(in: EnvironmentValues())
            return (Double(c.red), Double(c.green), Double(c.blue))
        }
        let (x, y) = (parts(a), parts(b))
        return rgb(x.0 + (y.0 - x.0) * t, x.1 + (y.1 - x.1) * t, x.2 + (y.2 - x.2) * t)
    }

    private static let behind: [Lock] = (0..<22).map { index in
        let t = CGFloat(index) / 21, side = t * 2 - 1
        let jitter = CGFloat((index * 37) % 11) / 11
        return Lock(from: CGPoint(x: 100 + side * 27, y: 40 + abs(side) * 16),
                    to: CGPoint(x: 100 + side * (43 + jitter * 9), y: 168 + jitter * 22),
                    bow: side * -11, width: 12 + jitter * 4, waves: 2.6 + Double(jitter), phase: Double(index) * 1.7)
    }

    /// The crown behind the headband, then the locks behind the neck.
    private static func backHair(_ context: GraphicsContext) {
        let crown = Path { path in
            path.move(to: CGPoint(x: 60, y: 84))
            path.addCurve(to: CGPoint(x: 100, y: 25), control1: CGPoint(x: 54, y: 46), control2: CGPoint(x: 74, y: 25))
            path.addCurve(to: CGPoint(x: 140, y: 84), control1: CGPoint(x: 126, y: 25), control2: CGPoint(x: 146, y: 46))
            path.closeSubpath()
        }
        context.fill(crown, with: .linearGradient(Gradient(colors: [blend(root, honey, 0.75), blend(root, honey, 0.35)]),
                                                  startPoint: CGPoint(x: 100, y: 25), endPoint: CGPoint(x: 100, y: 84)))
        for index in 0..<13 {
            let side = CGFloat(index) / 6 - 1
            let strand = Path { path in
                path.move(to: CGPoint(x: 100 + side * 33, y: 50 + side * side * 14))
                path.addQuadCurve(to: CGPoint(x: 100 + side * 20, y: 27 + side * side * 9),
                                  control: CGPoint(x: 100 + side * 33, y: 34 + side * side * 10))
            }
            context.stroke(strand, with: .color((index % 2 == 0 ? blonde : root).opacity(0.45)), lineWidth: 1)
        }
        draw(behind, in: context, dim: 0.22)
    }

    /// Over the shoulders: more on one side, where it falls ahead of the arm.
    private static let ahead: [Lock] = {
        let left: [Lock] = (0..<7).map { index in
            let t = CGFloat(index) / 6, jitter = CGFloat((index * 5) % 7) / 7
            return Lock(from: CGPoint(x: 66 - t * 3, y: 66 + t * 10), to: CGPoint(x: 66 - t * 17, y: 168 + jitter * 24),
                        bow: 11 + t * 6, width: 10 + jitter * 3, waves: 3.4 + Double(jitter), phase: Double(index) * 2.1)
        }
        let right: [Lock] = (0..<9).map { index in
            let t = CGFloat(index) / 8, jitter = CGFloat((index * 5) % 9) / 9
            return Lock(from: CGPoint(x: 134 + t * 3, y: 66 + t * 10), to: CGPoint(x: 136 + t * 18, y: 178 + jitter * 26),
                        bow: -11 - t * 7, width: 10 + jitter * 3.5, waves: 3.7 + Double(jitter), phase: Double(index) * 1.9 + 0.6)
        }
        return left + right
    }()

    private static func frontHair(_ context: GraphicsContext) { draw(ahead, in: context) }

    /// Between the forehead and the band the hair is dark at the roots, combed back, and thins out into the skin.
    private static func hairline(_ context: GraphicsContext) {
        let area = Path { path in
            path.move(to: CGPoint(x: 66.5, y: 84))
            path.addCurve(to: CGPoint(x: 100, y: 38), control1: CGPoint(x: 64, y: 54), control2: CGPoint(x: 78, y: 38))
            path.addCurve(to: CGPoint(x: 133.5, y: 84), control1: CGPoint(x: 122, y: 38), control2: CGPoint(x: 136, y: 54))
            path.addCurve(to: CGPoint(x: 122, y: 58), control1: CGPoint(x: 131, y: 72), control2: CGPoint(x: 128, y: 63))
            path.addCurve(to: CGPoint(x: 100, y: 50.5), control1: CGPoint(x: 116, y: 53), control2: CGPoint(x: 108, y: 50.5))
            path.addCurve(to: CGPoint(x: 78, y: 58), control1: CGPoint(x: 92, y: 50.5), control2: CGPoint(x: 84, y: 53))
            path.addCurve(to: CGPoint(x: 66.5, y: 84), control1: CGPoint(x: 72, y: 63), control2: CGPoint(x: 69, y: 72))
        }
        context.fill(area, with: .color(blend(root, honey, 0.30)))
        for index in 0..<61 {
            let side = CGFloat(index) / 30 - 1
            let jitter = CGFloat((index * 13) % 7) / 7
            // Along the hairline, and from there back towards the crown.
            let edge = CGPoint(x: 100 + side * 33, y: 49.5 + abs(side * side * side) * 26 + jitter * 3.2)
            let strand = Path { path in
                path.move(to: edge)
                path.addQuadCurve(to: CGPoint(x: 100 + side * 26, y: 40 + side * side * 14),
                                  control: CGPoint(x: 100 + side * 32, y: 45 + side * side * 14))
            }
            let color = index % 4 == 0 ? blonde : index % 4 == 2 ? honey : root
            context.stroke(strand, with: .color(color.opacity(0.62)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
        }
    }

    private static func headband(_ context: GraphicsContext) {
        let band = Path { path in
            path.move(to: CGPoint(x: 62, y: 84))
            path.addCurve(to: CGPoint(x: 100, y: 33), control1: CGPoint(x: 58, y: 54), control2: CGPoint(x: 74, y: 33))
            path.addCurve(to: CGPoint(x: 138, y: 84), control1: CGPoint(x: 126, y: 33), control2: CGPoint(x: 142, y: 54))
            path.addLine(to: CGPoint(x: 133, y: 82))
            path.addCurve(to: CGPoint(x: 100, y: 46), control1: CGPoint(x: 134, y: 60), control2: CGPoint(x: 121, y: 46))
            path.addCurve(to: CGPoint(x: 67, y: 82), control1: CGPoint(x: 79, y: 46), control2: CGPoint(x: 66, y: 60))
            path.closeSubpath()
        }
        context.fill(band, with: .linearGradient(Gradient(colors: [rgb(0.22, 0.22, 0.26), Self.band]), startPoint: CGPoint(x: 90, y: 33),
                                                 endPoint: CGPoint(x: 100, y: 60)))
        for (index, lift) in [CGFloat(3.5), 7.5].enumerated() {
            let fold = Path { path in
                path.move(to: CGPoint(x: 66, y: 66 - CGFloat(index)))
                path.addCurve(to: CGPoint(x: 134, y: 66 - CGFloat(index)), control1: CGPoint(x: 74, y: 28 + lift), control2: CGPoint(x: 126, y: 28 + lift))
            }
            context.stroke(fold, with: .color(.white.opacity(0.14)), lineWidth: 0.8)
        }
    }

    // MARK: Body

    private static func body(_ context: GraphicsContext) {
        let shoulders = Path { path in
            path.move(to: CGPoint(x: 86, y: 138))
            path.addCurve(to: CGPoint(x: 44, y: 163), control1: CGPoint(x: 84, y: 154), control2: CGPoint(x: 62, y: 156))
            path.addCurve(to: CGPoint(x: 20, y: 204), control1: CGPoint(x: 28, y: 169), control2: CGPoint(x: 21, y: 184))
            path.addLine(to: CGPoint(x: 180, y: 204))
            path.addCurve(to: CGPoint(x: 156, y: 163), control1: CGPoint(x: 179, y: 184), control2: CGPoint(x: 172, y: 169))
            path.addCurve(to: CGPoint(x: 114, y: 138), control1: CGPoint(x: 138, y: 156), control2: CGPoint(x: 116, y: 154))
            path.closeSubpath()
        }
        context.fill(shoulders, with: .linearGradient(Gradient(colors: [light, skin, shade.opacity(0.95)]), startPoint: CGPoint(x: 80, y: 145),
                                                      endPoint: CGPoint(x: 100, y: 215)))
        for side in [CGFloat(-1), 1] {
            let collar = Path { path in
                path.move(to: CGPoint(x: 100 + side * 7, y: 167))
                path.addQuadCurve(to: CGPoint(x: 100 + side * 36, y: 160), control: CGPoint(x: 100 + side * 20, y: 161))
            }
            context.stroke(collar, with: .color(shade.opacity(0.4)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        let shirt = Path { path in
            path.move(to: CGPoint(x: 57, y: 158))
            path.addLine(to: CGPoint(x: 71, y: 154))
            path.addCurve(to: CGPoint(x: 100, y: 191), control1: CGPoint(x: 73, y: 176), control2: CGPoint(x: 84, y: 191))
            path.addCurve(to: CGPoint(x: 129, y: 154), control1: CGPoint(x: 116, y: 191), control2: CGPoint(x: 127, y: 176))
            path.addLine(to: CGPoint(x: 143, y: 158))
            path.addCurve(to: CGPoint(x: 156, y: 204), control1: CGPoint(x: 144, y: 178), control2: CGPoint(x: 148, y: 192))
            path.addLine(to: CGPoint(x: 44, y: 204))
            path.addCurve(to: CGPoint(x: 57, y: 158), control1: CGPoint(x: 52, y: 192), control2: CGPoint(x: 56, y: 178))
        }
        context.fill(shirt, with: .linearGradient(Gradient(colors: [top, topShade]), startPoint: CGPoint(x: 90, y: 154), endPoint: CGPoint(x: 100, y: 212)))
        let seam = Path { path in
            path.move(to: CGPoint(x: 68, y: 155))
            path.addCurve(to: CGPoint(x: 100, y: 194.5), control1: CGPoint(x: 70, y: 179), control2: CGPoint(x: 82, y: 194.5))
            path.addCurve(to: CGPoint(x: 132, y: 155), control1: CGPoint(x: 118, y: 194.5), control2: CGPoint(x: 130, y: 179))
        }
        context.stroke(seam, with: .color(.white.opacity(0.4)), lineWidth: 0.9)
    }

    private static func neck(_ context: GraphicsContext) {
        let neck = Path { path in
            path.move(to: CGPoint(x: 83, y: 112))
            path.addCurve(to: CGPoint(x: 80, y: 156), control1: CGPoint(x: 85, y: 132), control2: CGPoint(x: 86, y: 146))
            path.addQuadCurve(to: CGPoint(x: 120, y: 156), control: CGPoint(x: 100, y: 168))
            path.addCurve(to: CGPoint(x: 117, y: 112), control1: CGPoint(x: 114, y: 146), control2: CGPoint(x: 115, y: 132))
            path.closeSubpath()
        }
        context.fill(neck, with: .linearGradient(Gradient(stops: [.init(color: shade, location: 0.25), .init(color: skin, location: 0.75),
                                                                 .init(color: light, location: 1)]),
                                                 startPoint: CGPoint(x: 100, y: 112), endPoint: CGPoint(x: 100, y: 164)))
    }

    private static func ears(_ context: GraphicsContext) {
        for side in [CGFloat(-1), 1] {
            let ear = Path(ellipseIn: CGRect(x: 100 + side * 33 - 5, y: 82, width: 10, height: 17))
            context.fill(ear, with: .color(blend(skin, shade, 0.3)))
        }
    }

    // MARK: Face

    private static func face(_ face: LemeFace, _ context: GraphicsContext) {
        let shape = Path { path in
            path.move(to: CGPoint(x: 67.5, y: 76))
            path.addCurve(to: CGPoint(x: 76.5, y: 114), control1: CGPoint(x: 67, y: 92), control2: CGPoint(x: 69.5, y: 105))
            path.addCurve(to: CGPoint(x: 100, y: 130.5), control1: CGPoint(x: 83, y: 122.5), control2: CGPoint(x: 90, y: 130.5))
            path.addCurve(to: CGPoint(x: 123.5, y: 114), control1: CGPoint(x: 110, y: 130.5), control2: CGPoint(x: 117, y: 122.5))
            path.addCurve(to: CGPoint(x: 132.5, y: 76), control1: CGPoint(x: 130.5, y: 105), control2: CGPoint(x: 133, y: 92))
            path.addCurve(to: CGPoint(x: 100, y: 45), control1: CGPoint(x: 132, y: 56), control2: CGPoint(x: 119, y: 45))
            path.addCurve(to: CGPoint(x: 67.5, y: 76), control1: CGPoint(x: 81, y: 45), control2: CGPoint(x: 68, y: 56))
        }
        context.fill(shape, with: .radialGradient(Gradient(stops: [.init(color: light, location: 0), .init(color: skin, location: 0.62), .init(color: blend(skin, shade, 0.55), location: 1)]),
                                                  center: CGPoint(x: 97, y: 80), startRadius: 4, endRadius: 52))
        var clipped = context
        clipped.clip(to: shape)
        for side in [CGFloat(-1), 1] {
            soft(clipped, CGPoint(x: 100 + side * 20, y: 103), 13, rgb(0.90, 0.48, 0.42), 0.34)
            soft(clipped, CGPoint(x: 100 + side * 20, y: 97), 8, .white, 0.26)
        }
        soft(clipped, CGPoint(x: 100, y: 66), 13, .white, 0.2)
        soft(clipped, CGPoint(x: 100, y: 124), 7, .white, 0.14)

        for side in [CGFloat(-1), 1] { eye(face, side, context) }
        nose(context)
        mouth(face, context)
    }

    private static func soft(_ context: GraphicsContext, _ point: CGPoint, _ radius: CGFloat, _ color: Color, _ strength: Double) {
        context.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                     with: .radialGradient(Gradient(colors: [color.opacity(strength), color.opacity(0)]), center: point, startRadius: 0, endRadius: radius))
    }

    private static func eye(_ face: LemeFace, _ side: CGFloat, _ context: GraphicsContext) {
        let center = CGPoint(x: 100 + side * 15.5, y: 86)
        let half: CGFloat = 7.9, open = max(1 - face.blink, 0.04)
        let up = 4.9 * open, down = 3.4 * open
        // The outer corner sits a little higher.
        let inner = CGPoint(x: center.x - side * half, y: center.y + 1), outer = CGPoint(x: center.x + side * half, y: center.y - 0.8)
        let white = Path { path in
            path.move(to: inner)
            path.addQuadCurve(to: outer, control: CGPoint(x: center.x - side * 0.5, y: center.y - up * 2))
            path.addQuadCurve(to: inner, control: CGPoint(x: center.x + side * 1, y: center.y + down * 2))
        }
        soft(context, CGPoint(x: center.x, y: center.y - 3), 11, root, 0.20)
        context.fill(white, with: .color(rgb(0.985, 0.97, 0.96)))
        var clipped = context
        clipped.clip(to: white)
        let pupil = CGPoint(x: center.x + face.look.x * 2.4, y: center.y - 0.3 + face.look.y * 2.1)
        func disc(_ radius: CGFloat, _ color: Color, _ dx: CGFloat = 0, _ dy: CGFloat = 0) {
            clipped.fill(Path(ellipseIn: CGRect(x: pupil.x + dx - radius, y: pupil.y + dy - radius, width: radius * 2, height: radius * 2)), with: .color(color))
        }
        disc(4.8, rgb(0.20, 0.11, 0.07))
        disc(4.0, rgb(0.40, 0.24, 0.14))
        disc(2.1, rgb(0.07, 0.04, 0.03))
        disc(1.35, .white, 1.7, -1.8)
        disc(0.7, .white.opacity(0.7), -1.8, 1.7)
        let lid = Path { path in
            path.move(to: inner)
            path.addQuadCurve(to: outer, control: CGPoint(x: center.x - side * 0.5, y: center.y - up * 2))
        }
        context.stroke(lid, with: .color(rgb(0.12, 0.07, 0.05)), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
        // Long lashes, longest at the outer corner.
        for index in 0..<10 {
            let t = CGFloat(index) / 9
            let s = 1 - t
            let control = CGPoint(x: center.x - side * 0.5, y: center.y - up * 2)
            let at = CGPoint(x: s * s * inner.x + 2 * s * t * control.x + t * t * outer.x, y: s * s * inner.y + 2 * s * t * control.y + t * t * outer.y)
            let length = 1.1 + t * 2.0, lean = side * (-0.25 + t * 1.25)
            let lash = Path { path in
                path.move(to: at)
                path.addQuadCurve(to: CGPoint(x: at.x + lean * length, y: at.y - length * (open > 0.4 ? 1 : -0.5)),
                                  control: CGPoint(x: at.x + lean * length * 0.3, y: at.y - length * 0.35))
            }
            context.stroke(lash, with: .color(rgb(0.10, 0.06, 0.05)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
        }
        let below = Path { path in
            path.move(to: CGPoint(x: inner.x + side * 2, y: inner.y + down * 0.5))
            path.addQuadCurve(to: outer, control: CGPoint(x: center.x + side * 1.5, y: center.y + down * 2 + 0.4))
        }
        context.stroke(below, with: .color(shade.opacity(0.7)), lineWidth: 0.7)
        // The brow rises when Leme thinks.
        let lift: CGFloat = face.isThinking ? 2.2 : 0
        let brow = Path { path in
            path.move(to: CGPoint(x: center.x - side * 8.5, y: center.y - 10.5 - lift))
            path.addQuadCurve(to: CGPoint(x: center.x + side * 11, y: center.y - 9.5 - lift), control: CGPoint(x: center.x + side * 3.5, y: center.y - 17 - lift))
            path.addQuadCurve(to: CGPoint(x: center.x - side * 8.8, y: center.y - 7.8 - lift), control: CGPoint(x: center.x + side * 3, y: center.y - 13 - lift))
        }
        context.fill(brow, with: .color(rgb(0.30, 0.19, 0.12).opacity(0.88)))
    }

    private static func nose(_ context: GraphicsContext) {
        soft(context, CGPoint(x: 99, y: 99), 5, .white, 0.30)
        let bridge = Path { path in
            path.move(to: CGPoint(x: 95, y: 84))
            path.addQuadCurve(to: CGPoint(x: 93.5, y: 101), control: CGPoint(x: 96.5, y: 94))
        }
        context.stroke(bridge, with: .color(shade.opacity(0.22)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        let tip = Path { path in
            path.move(to: CGPoint(x: 92.8, y: 101))
            path.addQuadCurve(to: CGPoint(x: 95.6, y: 105), control: CGPoint(x: 91.8, y: 105.2))
            path.addQuadCurve(to: CGPoint(x: 104.4, y: 105), control: CGPoint(x: 100, y: 107.6))
            path.addQuadCurve(to: CGPoint(x: 107.2, y: 101), control: CGPoint(x: 108.2, y: 105.2))
        }
        context.stroke(tip, with: .color(rgb(0.60, 0.35, 0.25).opacity(0.75)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
    }

    private static func mouth(_ face: LemeFace, _ context: GraphicsContext) {
        let wide: CGFloat = face.isThinking ? 9.5 : 15.2 - face.mouth * 2.4
        let y: CGFloat = 111.5
        let left = CGPoint(x: 100 - wide, y: y), right = CGPoint(x: 100 + wide, y: y)
        let depth: CGFloat = face.isThinking ? 3.2 : 11.5 + face.mouth * 5
        for side in [CGFloat(-1), 1] where !face.isThinking {
            let line = Path { path in
                path.move(to: CGPoint(x: 100 + side * 11.5, y: 103))
                path.addQuadCurve(to: CGPoint(x: 100 + side * (wide + 4), y: 113.5), control: CGPoint(x: 100 + side * (wide + 2.8), y: 106))
            }
            context.stroke(line, with: .color(shade.opacity(0.45)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
        }
        let lip = rgb(0.80, 0.38, 0.38)
        if face.isThinking {
            let closed = Path { path in
                path.move(to: left)
                path.addQuadCurve(to: right, control: CGPoint(x: 101, y: y + depth * 1.6))
            }
            context.stroke(closed, with: .color(lip), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
            context.stroke(closed, with: .color(rgb(0.55, 0.22, 0.23)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            return
        }
        // Lips around, then the open smile with the upper teeth.
        let around = Path { path in
            path.move(to: CGPoint(x: left.x - 1.6, y: y - 0.6))
            path.addQuadCurve(to: CGPoint(x: 96, y: y - 2.6), control: CGPoint(x: 90, y: y - 2.2))
            path.addQuadCurve(to: CGPoint(x: 104, y: y - 2.6), control: CGPoint(x: 100, y: y - 1.2))
            path.addQuadCurve(to: CGPoint(x: right.x + 1.6, y: y - 0.6), control: CGPoint(x: 110, y: y - 2.2))
            path.addQuadCurve(to: CGPoint(x: left.x - 1.6, y: y - 0.6), control: CGPoint(x: 100, y: y + depth * 2 + 2.5))
        }
        context.fill(around, with: .linearGradient(Gradient(colors: [blend(lip, shade, 0.2), rgb(0.89, 0.50, 0.49)]),
                                                   startPoint: CGPoint(x: 100, y: y - 3), endPoint: CGPoint(x: 100, y: y + depth)))
        let inside = Path { path in
            path.move(to: left)
            path.addQuadCurve(to: right, control: CGPoint(x: 100, y: y + 2.4))
            path.addQuadCurve(to: left, control: CGPoint(x: 100, y: y + depth * 2 - 3.5))
        }
        context.fill(inside, with: .color(rgb(0.38, 0.10, 0.12)))
        var clipped = context
        clipped.clip(to: inside)
        let teeth = Path { path in
            path.move(to: CGPoint(x: left.x, y: y - 2))
            path.addLine(to: CGPoint(x: right.x, y: y - 2))
            path.addLine(to: CGPoint(x: right.x, y: y + 1))
            path.addQuadCurve(to: CGPoint(x: left.x, y: y + 1), control: CGPoint(x: 100, y: y + 11))
            path.closeSubpath()
        }
        clipped.fill(teeth, with: .color(rgb(0.99, 0.98, 0.96)))
        soft(clipped, CGPoint(x: 100, y: y + depth), 7, rgb(0.86, 0.42, 0.42), 0.9)
    }
}
