import SwiftUI

/**
 The drawing of Leme, on a square of 400 units: a doll-like portrait with a large head, honey-blonde curls, a wide black
 headband, long lashes, a big smile and a lavender top, a paper cup in one hand and a V sign with the other.
 Everything but the face stands still within its own part; LemeAvatar moves the parts.
 */
enum LemePortrait {
    /// From the back to the front.
    enum Part: CaseIterable { case backdrop, hairBehind, body, head, nose, hairLeft, hairRight, band, cup, hand }

    static func draw(_ part: Part, in size: CGSize, context: GraphicsContext) {
        var context = context
        context.scaleBy(x: size.width / 400, y: size.height / 400)
        if part != .backdrop { settle(&context) }
        switch part {
        case .backdrop: backdrop(context)
        case .hairBehind: hairBehind(context)
        case .body: body(context)
        case .head: head(context)
        case .nose: nose(context)
        case .hairLeft: curls(leftCurls, context, rim: true)
        case .hairRight: curls(rightCurls, context, rim: true)
        case .band:
            headband(context)
            ears(context)
        case .cup: cupHand(context)
        case .hand: signHand(context)
        }
    }

    /// A little smaller and lower than drawn, which leaves room for the hair above.
    private static func settle(_ context: inout GraphicsContext) {
        context.translateBy(x: 200, y: 404)
        context.scaleBy(x: 0.93, y: 0.93)
        context.translateBy(x: -200, y: -404)
    }

    // MARK: Colours

    struct Tone {
        let r, g, b: Double
        init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }
        func mix(_ other: Tone, _ t: Double) -> Tone { Tone(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t) }
        var color: Color { Color(red: r, green: g, blue: b) }
        func alpha(_ a: Double) -> Color { Color(red: r, green: g, blue: b, opacity: a) }
    }

    private static let skin = Tone(0.91, 0.67, 0.51), glow = Tone(1.00, 0.86, 0.72), tan = Tone(0.78, 0.50, 0.35), deep = Tone(0.55, 0.30, 0.20)
    private static let root = Tone(0.23, 0.15, 0.10), brown = Tone(0.45, 0.29, 0.16), honey = Tone(0.76, 0.53, 0.28)
    private static let blonde = Tone(0.95, 0.77, 0.48), shine = Tone(1.00, 0.94, 0.76)
    private static let ink = Tone(0.10, 0.06, 0.05), lip = Tone(0.86, 0.36, 0.42), lipLight = Tone(0.97, 0.58, 0.60)
    private static let lavender = Tone(0.70, 0.69, 0.95), lavenderShade = Tone(0.52, 0.50, 0.82), black = Tone(0.09, 0.09, 0.11)

    // MARK: Tools

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func linear(_ stops: [(Tone, CGFloat)], _ from: CGPoint, _ to: CGPoint) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: stops.map { Gradient.Stop(color: $0.0.color, location: $0.1) }), startPoint: from, endPoint: to)
    }

    /// A soft spot of colour that fades out to nothing.
    private static func spot(_ context: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ tone: Tone, _ strength: Double) {
        var context = context
        context.translateBy(x: x, y: y)
        context.scaleBy(x: 1, y: ry / rx)
        let gradient = Gradient(stops: [.init(color: tone.alpha(strength), location: 0), .init(color: tone.alpha(strength * 0.55), location: 0.45),
                                        .init(color: tone.alpha(0), location: 1)])
        context.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: rx * 2, height: rx * 2)),
                     with: .radialGradient(gradient, center: .zero, startRadius: 0, endRadius: rx))
    }

    private static func blurred(_ context: GraphicsContext, _ radius: CGFloat) -> GraphicsContext {
        var context = context
        context.addFilter(.blur(radius: radius))
        return context
    }

    private static func round(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }

    /// A shape that is thick at the start and ends in a point: lashes, brow hairs.
    private static func taper(_ from: CGPoint, _ control: CGPoint, _ to: CGPoint, _ width: CGFloat) -> Path {
        let dx = to.x - from.x, dy = to.y - from.y, length = max(hypot(dx, dy), 0.1)
        let nx = -dy / length * width / 2, ny = dx / length * width / 2
        return Path { path in
            path.move(to: p(from.x + nx, from.y + ny))
            path.addQuadCurve(to: to, control: p(control.x + nx * 0.7, control.y + ny * 0.7))
            path.addQuadCurve(to: p(from.x - nx, from.y - ny), control: p(control.x - nx * 0.7, control.y - ny * 0.7))
            path.closeSubpath()
        }
    }

    private static func star(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat) -> Path {
        Path { path in
            path.move(to: p(x, y - size))
            path.addQuadCurve(to: p(x + size, y), control: p(x, y))
            path.addQuadCurve(to: p(x, y + size), control: p(x, y))
            path.addQuadCurve(to: p(x - size, y), control: p(x, y))
            path.addQuadCurve(to: p(x, y - size), control: p(x, y))
        }
    }

    // MARK: Backdrop

    /// The disc behind Leme; the crown reaches a little above it.
    static let disc = CGRect(x: 14, y: 26, width: 372, height: 372)

    private static func backdrop(_ context: GraphicsContext) {
        let circle = Path(ellipseIn: disc)
        context.fill(circle, with: linear([(Tone(1.00, 0.94, 0.96), 0), (Tone(0.95, 0.89, 0.99), 0.55), (Tone(0.84, 0.80, 0.98), 1)], p(120, 26), p(280, 398)))
        var inside = context
        inside.clip(to: circle)
        spot(inside, 200, 190, 190, 190, Tone(1, 1, 1), 0.75)
        for (x, y, size) in [(CGFloat(56), CGFloat(150), CGFloat(9)), (352, 128, 11), (338, 176, 5), (44, 200, 5)] {
            inside.fill(star(x, y, size), with: .color(.white.opacity(0.95)))
        }
    }

    /// Stars that come and go around the head while Leme thinks.
    static func sparks(_ context: GraphicsContext, time: Double, strength: CGFloat) {
        guard strength > 0.01 else { return }
        for (index, place) in [(CGFloat(346), CGFloat(44), CGFloat(18)), (374, 84, 10), (322, 14, 8)].enumerated() {
            let beat = CGFloat(0.55 + 0.45 * sin(time * 3.4 - Double(index) * 1.1))
            context.fill(star(place.0, place.1, place.2 * (0.6 + 0.4 * beat) * strength), with: .color(Tone(0.79, 0.16, 0.47).alpha(Double(beat * strength))))
        }
    }

    // MARK: Curls

    /// A lock along a curve that waves from side to side, tighter and wider towards the end.
    private struct Curl {
        let a, b, c, d: CGPoint
        let width: CGFloat
        let waves: Double
        let phase: Double
        let light: Double

        private func along(_ t: CGFloat) -> (CGPoint, CGPoint) {
            let s = 1 - t
            let x = s * s * s * a.x + 3 * s * s * t * b.x + 3 * s * t * t * c.x + t * t * t * d.x
            let y = s * s * s * a.y + 3 * s * s * t * b.y + 3 * s * t * t * c.y + t * t * t * d.y
            let dx = 3 * s * s * (b.x - a.x) + 6 * s * t * (c.x - b.x) + 3 * t * t * (d.x - c.x)
            let dy = 3 * s * s * (b.y - a.y) + 6 * s * t * (c.y - b.y) + 3 * t * t * (d.y - c.y)
            let length = max(hypot(dx, dy), 0.1)
            return (CGPoint(x: x, y: y), CGPoint(x: -dy / length, y: dx / length))
        }

        func turn(_ t: CGFloat) -> CGFloat { CGFloat(sin(Double(t) * waves * 2 * .pi + phase)) }

        /// `across` is -1 to 1 over the width of the lock.
        func point(_ t: CGFloat, _ across: CGFloat) -> CGPoint {
            let (point, normal) = along(t)
            let swing = turn(t) * width * (0.03 + 0.36 * min(t * 1.5, 1))
            let end: CGFloat = t > 0.8 ? max((1 - t) / 0.2, 0.04) : 1
            let start = min(0.55 + t * 2, 1)
            // The ribbon seems to twist: it is narrower where it swings through the middle.
            let twist = 0.80 + 0.20 * abs(turn(t))
            let half = width / 2 * end.squareRoot() * start * twist
            let off = swing + across * half
            return CGPoint(x: point.x + normal.x * off, y: point.y + normal.y * off)
        }

        func shape() -> Path {
            let steps = (0...44).map { CGFloat($0) / 44 }
            return Path { path in
                path.addLines(steps.map { point($0, -1) } + steps.reversed().map { point($0, 1) })
                path.closeSubpath()
            }
        }

        func strand(_ across: CGFloat, _ from: CGFloat, _ to: CGFloat) -> Path {
            let count = max(Int((to - from) * 44), 4)
            return Path { path in path.addLines((0...count).map { point(from + (to - from) * CGFloat($0) / CGFloat(count), across) }) }
        }
    }

    private static func curls(_ all: [Curl], _ context: GraphicsContext, rim: Bool = false, dim: Double = 0) {
        if rim { for curl in all { context.stroke(curl.shape(), with: .color(.white.opacity(0.9)), style: round(3)) } }
        for curl in all {
            let shape = curl.shape()
            let top = brown.mix(honey, 0.15 + curl.light * 0.35), middle = honey.mix(blonde, curl.light * 0.45), end = honey.mix(blonde, 0.45 + curl.light * 0.55)
            context.fill(shape, with: linear([(top, 0), (middle, 0.28), (end, 1)], curl.a, curl.d))
            var inside = context
            inside.clip(to: shape)
            // One dark side, then the strands.
            inside.stroke(curl.strand(0.85, 0, 1), with: .color(brown.alpha(0.42)), style: round(curl.width * 0.24))
            let strands = dim > 0 ? 6 : 10
            for index in 0..<strands {
                let across = CGFloat(index) / (CGFloat(strands - 1) / 2) - 1
                let tone = index % 3 == 0 ? root : index % 3 == 1 ? blonde : honey
                inside.stroke(curl.strand(across * 0.9, 0, 1), with: .color(tone.alpha(index % 3 == 0 ? 0.24 : 0.60)), style: round(0.9))
            }
            // Light where the lock bends towards the eye, shadow where it bends away.
            let bends = Int(curl.waves * 2) + 1
            for bend in 0...bends {
                let t = CGFloat((Double(bend) * .pi + .pi / 2 - curl.phase) / (2 * .pi * curl.waves))
                guard t > 0.05, t < 0.96 else { continue }
                let reach = CGFloat(0.13 / curl.waves), from = max(t - reach, 0), to = min(t + reach, 1)
                if bend % 2 == 0 {
                    for across in [CGFloat(-0.45), -0.2, 0.05] {
                        inside.stroke(curl.strand(across, from, to), with: .color(shine.alpha(0.50 + curl.light * 0.25)), style: round(1.5))
                    }
                } else {
                    inside.stroke(curl.strand(0.1, from, to), with: .color(root.alpha(0.20)), style: round(curl.width * 0.3))
                }
            }
            context.stroke(shape, with: .color(brown.mix(root, 0.3).alpha(0.30)), style: round(0.7))
            if dim > 0 { context.fill(shape, with: .color(root.alpha(dim))) }
        }
    }

    private static func jitter(_ index: Int, _ step: Int, _ of: Int) -> CGFloat { CGFloat((index * step) % of) / CGFloat(of) }

    /// Behind the neck and shoulders.
    private static let behindCurls: [Curl] = (0..<26).map { index in
        let side = CGFloat(index) / 12.5 - 1, j = jitter(index, 7, 13)
        return Curl(a: p(200 + side * 96, 80 + abs(side) * 50), b: p(200 + side * 140, 160), c: p(200 + side * (146 + j * 12), 270),
                    d: p(200 + side * (120 + j * 34), 372 + j * 34), width: 20 + j * 9, waves: 4.0 + Double(j) * 0.9, phase: Double(index) * 0.7 + Double(j),
                    light: Double(jitter(index, 5, 9)))
    }

    /// From under the crown and down over the sides of the head.
    private static let sideCurls: [Curl] = (0..<18).map { index in
        let side: CGFloat = index % 2 == 0 ? -1 : 1, t = CGFloat(index / 2) / 8, j = jitter(index, 5, 17)
        return Curl(a: p(200 + side * (40 + t * 44), 4 + t * 40), b: p(200 + side * (122 - t * 2), 6 + t * 44), c: p(200 + side * (156 - t * 22), 110 + t * 20),
                    d: p(200 + side * (142 - t * 20 + j * 10), 250 + t * 30 + j * 26), width: 21 + j * 7, waves: 3.0 + Double(j) * 0.8,
                    phase: Double(index / 2) * 0.8 + Double(j), light: 0.25 + Double(jitter(index, 3, 7)) * 0.75)
    }

    /// In front of the shoulder, from under the band and behind the ear.
    private static let leftCurls: [Curl] = (0..<8).map { index in
        let t = CGFloat(index) / 7, j = jitter(index, 3, 8)
        return Curl(a: p(98 - t * 6, 146 + t * 6), b: p(74 - t * 14, 222), c: p(98 - t * 46, 296), d: p(110 - t * 60, 384 + j * 18),
                    width: 17 + j * 7, waves: 3.8 + Double(j) * 0.9, phase: Double(index) * 0.8 + Double(j), light: 0.35 + Double(j) * 0.65)
    }

    private static let rightCurls: [Curl] = (0..<10).map { index in
        let t = CGFloat(index) / 9, j = jitter(index, 3, 10)
        return Curl(a: p(302 + t * 6, 142 + t * 8), b: p(328 + t * 14, 222), c: p(296 + t * 54, 300), d: p(284 + t * 70, 392 + j * 18),
                    width: 17 + j * 8, waves: 4.0 + Double(j) * 0.9, phase: Double(index) * 0.8 + Double(j) + 1.6, light: 0.35 + Double(j) * 0.65)
    }

    private static func hairBehind(_ context: GraphicsContext) {
        let mass = Path { path in
            path.move(to: p(92, 210))
            path.addCurve(to: p(124, 24), control1: p(62, 130), control2: p(76, 54))
            path.addCurve(to: p(204, -18), control1: p(140, 0), control2: p(170, -18))
            path.addCurve(to: p(278, 26), control1: p(238, -18), control2: p(264, 2))
            path.addCurve(to: p(308, 210), control1: p(326, 56), control2: p(338, 130))
            path.addCurve(to: p(334, 396), control1: p(346, 270), control2: p(350, 340))
            path.addLine(to: p(66, 396))
            path.addCurve(to: p(92, 210), control1: p(50, 340), control2: p(54, 270))
        }
        for curl in behindCurls + sideCurls { context.stroke(curl.shape(), with: .color(.white.opacity(0.95)), style: round(6)) }
        context.stroke(mass, with: .color(.white.opacity(0.95)), style: round(6))
        flyaways(context)
        context.fill(mass, with: linear([(honey, 0), (brown, 0.35), (root.mix(brown, 0.95), 1)], p(200, -14), p(200, 392)))
        curls(behindCurls, context, dim: 0.20)
        curls(sideCurls, context)
        crown(context)
    }

    /// Single hairs that have come loose along the outside.
    private static func flyaways(_ context: GraphicsContext) {
        for index in 0..<26 {
            let side: CGFloat = index % 2 == 0 ? -1 : 1, t = CGFloat(index / 2) / 12, j = jitter(index, 7, 11)
            let hair = Curl(a: p(200 + side * (96 + t * 30), 30 + t * 120), b: p(200 + side * (150 + j * 14), 60 + t * 130), c: p(200 + side * (160 + j * 12), 140 + t * 130),
                            d: p(200 + side * (146 + j * 24), 220 + t * 150), width: 13, waves: 3 + Double(j) * 2, phase: Double(index), light: 1)
            context.stroke(hair.strand(0, 0, 1), with: .color((index % 3 == 0 ? shine : honey).alpha(0.75)), style: round(0.9))
        }
    }

    /// The hair behind the band is swept back over the top of the head, and the curls come out from under it.
    private static func crown(_ context: GraphicsContext) {
        let cap = Path { path in
            path.move(to: p(92, 122))
            path.addCurve(to: p(204, -18), control1: p(88, 46), control2: p(136, -18))
            path.addCurve(to: p(308, 122), control1: p(268, -18), control2: p(314, 46))
            path.closeSubpath()
        }
        for side in [CGFloat(-1), 1] { spot(context, 200 + side * 100, 74, 26, 50, root, 0.42) }
        context.fill(cap, with: linear([(honey.mix(blonde, 0.3), 0), (honey, 0.4), (brown, 1)], p(200, -18), p(200, 90)))
        var inside = context
        inside.clip(to: cap)
        for index in 0..<130 {
            let side = CGFloat(index) / 64.5 - 1, j = jitter(index, 11, 19)
            let low = p(200 + side * 122, 58 + side * side * 78), high = p(205 + side * 70 + j * 6, -16 + side * side * 40 + j * 12)
            let strand = Path { path in
                path.move(to: low)
                path.addCurve(to: high, control1: p(low.x + side * 6, low.y - 36), control2: p(high.x + side * 26, high.y + 14))
            }
            let tone = index % 5 == 0 ? shine : index % 5 == 1 ? blonde : index % 5 == 2 ? brown : index % 5 == 3 ? honey : root
            inside.stroke(strand, with: .color(tone.alpha(index % 5 == 4 ? 0.22 : 0.50)), style: round(1.4))
        }
        blurred(inside, 5).stroke(Path { path in
            path.move(to: p(124, 40))
            path.addCurve(to: p(280, 36), control1: p(152, -8), control2: p(246, -10))
        }, with: .color(shine.alpha(0.60)), style: round(8))
    }

    // MARK: Body

    private static func body(_ context: GraphicsContext) {
        let shoulders = Path { path in
            path.move(to: p(176, 268))
            path.addCurve(to: p(166, 326), control1: p(177, 296), control2: p(178, 316))
            path.addCurve(to: p(112, 352), control1: p(150, 337), control2: p(128, 338))
            path.addCurve(to: p(92, 410), control1: p(98, 364), control2: p(93, 386))
            path.addLine(to: p(308, 410))
            path.addCurve(to: p(288, 352), control1: p(307, 386), control2: p(302, 364))
            path.addCurve(to: p(234, 326), control1: p(272, 338), control2: p(250, 337))
            path.addCurve(to: p(224, 268), control1: p(222, 316), control2: p(223, 296))
            path.closeSubpath()
        }
        context.stroke(shoulders, with: .color(.white.opacity(0.9)), style: round(5))
        context.fill(shoulders, with: linear([(tan, 0), (skin, 0.45), (skin.mix(tan, 0.5), 1)], p(190, 280), p(210, 410)))
        var inside = context
        inside.clip(to: shoulders)
        // The shadow of the chin, the collarbones and the light on the shoulders.
        blurred(inside, 6).fill(Path(ellipseIn: CGRect(x: 156, y: 268, width: 88, height: 46)), with: .color(deep.alpha(0.55)))
        spot(inside, 128, 356, 24, 16, glow, 0.75)
        spot(inside, 272, 356, 24, 16, glow, 0.75)
        for side in [CGFloat(-1), 1] {
            let bone = Path { path in
                path.move(to: p(200 + side * 8, 343))
                path.addQuadCurve(to: p(200 + side * 58, 338), control: p(200 + side * 30, 334))
            }
            blurred(inside, 1.6).stroke(bone, with: .color(deep.alpha(0.35)), style: round(3))
            blurred(inside, 1.4).stroke(bone.offsetBy(dx: 0, dy: -4), with: .color(glow.alpha(0.55)), style: round(2.4))
        }
        let top = Path { path in
            path.move(to: p(134, 336))
            path.addLine(to: p(154, 330))
            path.addCurve(to: p(200, 384), control1: p(156, 362), control2: p(172, 384))
            path.addCurve(to: p(246, 330), control1: p(228, 384), control2: p(244, 362))
            path.addLine(to: p(266, 336))
            path.addCurve(to: p(280, 410), control1: p(266, 370), control2: p(272, 392))
            path.addLine(to: p(120, 410))
            path.addCurve(to: p(134, 336), control1: p(128, 392), control2: p(134, 370))
        }
        blurred(inside, 4).fill(top.offsetBy(dx: 0, dy: 3), with: .color(deep.alpha(0.35)))
        context.fill(top, with: linear([(lavender.mix(Tone(1, 1, 1), 0.25), 0), (lavender, 0.4), (lavenderShade, 1)], p(170, 330), p(220, 412)))
        for (inset, alpha) in [(CGFloat(3), 0.55), (6.5, 0.30)] {
            let seam = Path { path in
                path.move(to: p(154 - inset, 331.5))
                path.addCurve(to: p(200, 384 + inset), control1: p(156 - inset, 364), control2: p(171, 384 + inset))
                path.addCurve(to: p(246 + inset, 331.5), control1: p(229, 384 + inset), control2: p(244 + inset, 364))
            }
            context.stroke(seam, with: .color(.white.opacity(alpha)), style: round(1.1))
        }
    }

    // MARK: Head

    static let face = Path { path in
        path.move(to: p(102, 160))
        path.addCurve(to: p(132, 249), control1: p(100, 196), control2: p(112, 229))
        path.addCurve(to: p(200, 294), control1: p(150, 268), control2: p(170, 294))
        path.addCurve(to: p(268, 249), control1: p(230, 294), control2: p(250, 268))
        path.addCurve(to: p(298, 160), control1: p(288, 229), control2: p(300, 196))
        path.addCurve(to: p(200, 72), control1: p(297, 104), control2: p(256, 72))
        path.addCurve(to: p(102, 160), control1: p(144, 72), control2: p(103, 104))
    }

    private static func head(_ context: GraphicsContext) {
        context.stroke(face, with: .color(.white.opacity(0.95)), style: round(5))
        context.fill(face, with: .radialGradient(
            Gradient(stops: [.init(color: skin.mix(glow, 0.55).color, location: 0), .init(color: skin.color, location: 0.55), .init(color: skin.mix(tan, 0.75).color, location: 1)]),
            center: p(192, 176), startRadius: 10, endRadius: 132))
        var inside = context
        inside.clip(to: face)
        // Sun-kissed at the edges, rosy cheeks, and light where the skin catches it.
        blurred(inside, 9).stroke(face, with: .color(tan.alpha(0.75)), style: round(16))
        for side in [CGFloat(-1), 1] {
            spot(inside, 200 + side * 62, 232, 34, 24, Tone(0.93, 0.42, 0.40), 0.42)
            spot(inside, 200 + side * 68, 214, 26, 13, glow, 0.80)
            spot(inside, 200 + side * 72, 211, 11, 4.5, Tone(1, 1, 1), 0.38)
            spot(inside, 200 + side * 47, 172, 40, 28, deep, 0.26)
        }
        spot(inside, 188, 112, 50, 24, glow, 0.85)
        spot(inside, 178, 106, 22, 8, Tone(1, 1, 1), 0.50)
        spot(inside, 200, 284, 16, 7, glow, 0.75)
        blurred(inside, 3).stroke(Path { path in
            path.move(to: p(186, 278))
            path.addQuadCurve(to: p(214, 278), control: p(200, 281))
        }, with: .color(deep.alpha(0.22)), style: round(4))
        hairline(context)
    }

    private static func ears(_ context: GraphicsContext) {
        var context = context
        context.clip(to: face, options: .inverse)
        for side in [CGFloat(-1), 1] {
            let ear = Path { path in
                path.move(to: p(200 + side * 92, 168))
                path.addCurve(to: p(200 + side * 109, 173), control1: p(200 + side * 97, 157), control2: p(200 + side * 108, 158))
                path.addCurve(to: p(200 + side * 91, 209), control1: p(200 + side * 109, 190), control2: p(200 + side * 101, 213))
                path.closeSubpath()
            }
            context.stroke(ear, with: .color(.white.opacity(0.9)), style: round(4))
            context.fill(ear, with: linear([(skin.mix(glow, 0.2), 0), (tan, 1)], p(200 + side * 114, 156), p(200 + side * 94, 218)))
            let fold = Path { path in
                path.move(to: p(200 + side * 99, 169))
                path.addCurve(to: p(200 + side * 99, 201), control1: p(200 + side * 108, 164), control2: p(200 + side * 106, 190))
            }
            context.stroke(fold, with: .color(deep.alpha(0.50)), style: round(1.6))
        }
    }

    /// The hair between the forehead and the band: combed back, dark at the roots and streaked with blonde. It thins out
    /// into the skin, so that it does not look like a fringe.
    private static func hairline(_ context: GraphicsContext) {
        let area = Path { path in
            path.move(to: p(97, 172))
            path.addCurve(to: p(200, 46), control1: p(88, 94), control2: p(138, 46))
            path.addCurve(to: p(303, 172), control1: p(262, 46), control2: p(312, 94))
            path.addCurve(to: p(280, 116), control1: p(297, 150), control2: p(293, 132))
            path.addCurve(to: p(200, 82), control1: p(262, 95), control2: p(232, 82))
            path.addCurve(to: p(120, 116), control1: p(168, 82), control2: p(138, 95))
            path.addCurve(to: p(97, 172), control1: p(107, 132), control2: p(103, 150))
        }
        blurred(context, 5).fill(area, with: .color(brown.mix(tan, 0.45).alpha(0.65)))
        blurred(context, 1.6).fill(area.offsetBy(dx: 0, dy: -4), with: linear([(brown, 0), (honey.mix(brown, 0.35), 0.5), (root.mix(brown, 0.5), 1)], p(200, 88), p(200, 48)))
        let soft = blurred(context, 0.7)
        for index in 0..<170 {
            let side = CGFloat(index) / 84.5 - 1, j = jitter(index, 13, 29), reach = abs(side)
            let low = reach * reach * 26 + reach * reach * reach * reach * reach * 46
            let edge = p(200 + side * 98, 77 + low + j * 7)
            let back = p(200 + side * 88 + 20 * (1 - reach), 44 + reach * reach * 34 + reach * reach * reach * reach * 42)
            let strand = Path { path in
                path.move(to: edge)
                path.addQuadCurve(to: back, control: p(edge.x + side * 4 + 2, edge.y - 17))
            }
            let tone = index % 6 == 0 ? shine : index % 6 == 2 ? blonde : index % 6 == 4 ? root : index % 6 == 5 ? brown : honey
            let strength = index % 6 == 4 ? 0.24 : 0.52
            soft.stroke(strand, with: .linearGradient(Gradient(stops: [.init(color: tone.mix(tan, 0.5).alpha(0), location: 0), .init(color: tone.alpha(strength), location: 0.45),
                                                                       .init(color: tone.alpha(strength * 0.8), location: 1)]), startPoint: edge, endPoint: back), style: round(1.7))
        }
        blurred(context, 3.5).stroke(Path { path in
            path.move(to: p(128, 100))
            path.addCurve(to: p(262, 90), control1: p(150, 68), control2: p(220, 58))
        }, with: .color(shine.alpha(0.45)), style: round(5))
        // Fine new hairs at the temples.
        for side in [CGFloat(-1), 1] {
            for index in 0..<7 {
                let t = CGFloat(index) / 6
                let from = p(200 + side * (86 + t * 9), 122 + t * 34)
                context.fill(taper(from, p(from.x - side * 7, from.y + 6), p(from.x - side * (5 - t * 3), from.y + 15), 1.2), with: .color(brown.alpha(0.55)))
            }
        }
    }

    private static func headband(_ context: GraphicsContext) {
        let band = Path { path in
            path.move(to: p(92, 176))
            path.addCurve(to: p(200, 18), control1: p(76, 88), control2: p(126, 18))
            path.addCurve(to: p(308, 176), control1: p(274, 18), control2: p(324, 88))
            path.addLine(to: p(299, 168))
            path.addCurve(to: p(200, 57), control1: p(300, 100), control2: p(256, 57))
            path.addCurve(to: p(101, 168), control1: p(144, 57), control2: p(100, 100))
            path.closeSubpath()
        }
        blurred(context, 3).fill(band.offsetBy(dx: 0, dy: 3), with: .color(root.alpha(0.55)))
        context.stroke(band, with: .color(.white.opacity(0.55)), style: round(2))
        context.fill(band, with: linear([(Tone(0.24, 0.24, 0.28), 0), (black, 0.5), (Tone(0.05, 0.05, 0.06), 1)], p(170, 18), p(210, 170)))
        var inside = context
        inside.clip(to: band)
        // Gathered fabric: folds that follow the head.
        for index in 0..<7 {
            let t = CGFloat(index) / 6
            let fold = Path { path in
                path.move(to: p(90 + t * 10, 172 - t * 6))
                path.addCurve(to: p(200, 21 + t * 34), control1: p(78 + t * 23, 90 + t * 10), control2: p(127 + t * 16, 21 + t * 34))
                path.addCurve(to: p(310 - t * 10, 172 - t * 6), control1: p(273 - t * 16, 21 + t * 34), control2: p(322 - t * 23, 90 + t * 10))
            }
            let bright = index % 2 == 0
            inside.stroke(fold, with: .color(bright ? Color.white.opacity(0.13) : Color.black.opacity(0.55)), style: round(bright ? 1.6 : 2.4))
        }
        blurred(inside, 5).stroke(Path { path in
            path.move(to: p(120, 80))
            path.addQuadCurve(to: p(208, 35), control: p(152, 40))
        }, with: .color(.white.opacity(0.42)), style: round(7))
    }

    private static func nose(_ context: GraphicsContext) {
        for side in [CGFloat(-1), 1] {
            let bridge = Path { path in
                path.move(to: p(200 + side * 14, 164))
                path.addQuadCurve(to: p(200 + side * 14, 214), control: p(200 + side * 7, 192))
            }
            blurred(context, 3.6).stroke(bridge, with: .color(tan.alpha(0.42)), style: round(5))
            let wing = Path { path in
                path.move(to: p(200 + side * 16, 216))
                path.addQuadCurve(to: p(200 + side * 13, 231), control: p(200 + side * 22, 226))
            }
            blurred(context, 0.9).stroke(wing, with: .color(deep.alpha(0.55)), style: round(2))
            blurred(context, 0.8).fill(Path(ellipseIn: CGRect(x: 200 + side * 8.5 - 4.6, y: 228, width: 9.2, height: 4.6)), with: .color(deep.mix(ink, 0.35).alpha(0.8)))
        }
        blurred(context, 2.5).fill(Path(ellipseIn: CGRect(x: 187, y: 229, width: 26, height: 7)), with: .color(deep.alpha(0.35)))
        let light = Path { path in
            path.move(to: p(199, 160))
            path.addQuadCurve(to: p(199, 212), control: p(200.5, 190))
        }
        blurred(context, 2.2).stroke(light, with: .color(glow.alpha(0.95)), style: round(5.5))
        spot(context, 199, 219, 11, 8, glow, 1)
        spot(context, 197, 217, 5, 3.6, Tone(1, 1, 1), 0.95)
    }

    // MARK: The living face

    static func liveFace(_ pose: LemePose, in size: CGSize, context: GraphicsContext) {
        var context = context
        context.scaleBy(x: size.width / 400, y: size.height / 400)
        settle(&context)
        for side in [CGFloat(-1), 1] {
            eye(pose, side, context)
            brow(pose, side, context)
        }
        mouth(pose, context)
    }

    private static func eye(_ pose: LemePose, _ side: CGFloat, _ context: GraphicsContext) {
        let scale: CGFloat = 1.10
        // Outwards is positive on both sides.
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { p(200 + side * (47 + x * scale), 182 + y * scale) }
        func mid(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        let blink = min(max(pose.blink, side > 0 ? pose.wink : 0, 0), 1)
        let inner = p(-25, 6), outer = p(27, -5)
        let low1 = p(-9, 14), low2 = p(17, 11)
        let up1 = p(mid(-15, low1.x, blink), mid(-18, low1.y, blink)), up2 = p(mid(13, low2.x, blink), mid(-24, low2.y, blink))
        func lid(_ t: CGFloat) -> CGPoint {
            let s = 1 - t
            let x = s * s * s * inner.x + 3 * s * s * t * up1.x + 3 * s * t * t * up2.x + t * t * t * outer.x
            let y = s * s * s * inner.y + 3 * s * s * t * up1.y + 3 * s * t * t * up2.y + t * t * t * outer.y
            return p(x, y)
        }
        let opening = Path { path in
            path.move(to: at(inner.x, inner.y))
            path.addCurve(to: at(outer.x, outer.y), control1: at(up1.x, up1.y), control2: at(up2.x, up2.y))
            path.addCurve(to: at(inner.x, inner.y), control1: at(low2.x, low2.y), control2: at(low1.x, low1.y))
        }
        // The lid, with warm shadow and a crease above it.
        let lidShape = Path { path in
            path.move(to: at(-26, 5))
            path.addCurve(to: at(33, -10), control1: at(-17, -31), control2: at(16, -39))
            path.addCurve(to: at(-26, 5), control1: at(up2.x, up2.y + 2), control2: at(up1.x, up1.y + 2))
        }
        context.fill(lidShape, with: .linearGradient(Gradient(colors: [deep.alpha(0.30), skin.mix(tan, 0.45).alpha(0.9), deep.alpha(0.55)]),
                                                     startPoint: at(0, -32), endPoint: at(0, mid(-14, 8, blink))))
        let crease = Path { path in
            path.move(to: at(-23, -3))
            path.addCurve(to: at(31, -13), control1: at(-14, -30), control2: at(15, -37))
        }
        context.stroke(crease, with: .color(deep.alpha(0.70)), style: round(1.7))
        if blink < 0.96 {
            context.fill(opening, with: linear([(Tone(0.84, 0.80, 0.80), 0), (Tone(1, 0.99, 0.98), 0.45), (Tone(0.97, 0.94, 0.93), 1)], at(0, -20), at(0, 12)))
            var inside = context
            inside.clip(to: opening)
            iris(pose, at(pose.look.x * 6 * side + 1.2, -2 + pose.look.y * 6), 17.5 * scale, inside)
            // The lid's shadow on the eye.
            inside.stroke(Path { path in
                path.move(to: at(inner.x, inner.y))
                path.addCurve(to: at(outer.x, outer.y), control1: at(up1.x, up1.y), control2: at(up2.x, up2.y))
            }, with: .color(ink.alpha(0.30)), style: round(9))
            inside.fill(Path(ellipseIn: CGRect(x: at(-24, 4).x - 3, y: at(-24, 4).y - 2.5, width: 6, height: 6)), with: .color(Tone(0.90, 0.55, 0.52).alpha(0.8)))
        }
        // Along the lower lid: a wet line of light and small lashes.
        let below = Path { path in
            path.move(to: at(inner.x + 3, inner.y + 2))
            path.addCurve(to: at(outer.x, outer.y), control1: at(low1.x, low1.y + 1.5), control2: at(low2.x, low2.y + 1.5))
        }
        context.stroke(below, with: .color(deep.alpha(0.55)), style: round(1.3))
        for index in 0..<8 {
            let t = 0.36 + CGFloat(index) * 0.08, s = 1 - t
            let x = s * s * s * inner.x + 3 * s * s * t * low1.x + 3 * s * t * t * low2.x + t * t * t * outer.x
            let y = s * s * s * inner.y + 3 * s * s * t * low1.y + 3 * s * t * t * low2.y + t * t * t * outer.y + 1.5
            let length = 3.5 + t * 3
            context.fill(taper(at(x, y), at(x + length * 0.2, y + length * 0.6), at(x + length * 0.7, y + length), 1.1), with: .color(ink.alpha(0.75)))
        }
        // The lash line grows into a wing at the outer corner.
        let line = Path { path in
            path.move(to: at(inner.x - 1, inner.y + 1))
            path.addCurve(to: at(outer.x, outer.y), control1: at(up1.x, up1.y), control2: at(up2.x, up2.y))
            path.addQuadCurve(to: at(35, mid(-13, -6, blink)), control: at(32, mid(-7, -5, blink)))
            path.addCurve(to: at(inner.x - 1, inner.y + 1), control1: at(up2.x + 3, up2.y - 3.6), control2: at(up1.x, up1.y - 2.4))
        }
        context.fill(line, with: .color(ink.color))
        for index in 0..<14 {
            let t = 0.12 + CGFloat(index) * 0.066
            let base = lid(t), length = 4.5 + t * 14 + (index % 3 == 1 ? 2.5 : 0), lean = -0.35 + t * 1.35
            let up = mid(1, -0.55, blink)
            let tip = p(base.x + lean * length * 0.75, base.y - length * up * (1.05 - t * 0.30))
            let bend = p(base.x + lean * length * 0.62, base.y - length * up * 0.30)
            context.fill(taper(at(base.x, base.y - 1), at(bend.x, bend.y), at(tip.x, tip.y), 2.0), with: .color(ink.color))
        }
    }

    private static func iris(_ pose: LemePose, _ center: CGPoint, _ radius: CGFloat, _ context: GraphicsContext) {
        func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: center.x + x - r, y: center.y + y - r, width: r * 2, height: r * 2)) }
        context.fill(disc(0, 0, radius), with: .color(Tone(0.15, 0.08, 0.05).color))
        context.fill(disc(0, 0, radius * 0.90), with: .linearGradient(
            Gradient(colors: [Tone(0.13, 0.07, 0.04).color, Tone(0.28, 0.14, 0.08).color, Tone(0.58, 0.33, 0.17).color]),
            startPoint: p(center.x, center.y - radius), endPoint: p(center.x, center.y + radius)))
        for index in 0..<22 {
            let angle = Double(index) / 22 * 2 * .pi
            let x = CGFloat(cos(angle)), y = CGFloat(sin(angle))
            let ray = Path { path in
                path.move(to: p(center.x + x * radius * 0.5, center.y + y * radius * 0.5))
                path.addLine(to: p(center.x + x * radius * 0.84, center.y + y * radius * 0.84))
            }
            context.stroke(ray, with: .color(Tone(0.86, 0.56, 0.30).alpha(y > 0 ? 0.36 : 0.08)), style: round(1))
        }
        context.fill(disc(0, 0, radius * 0.46), with: .color(Tone(0.05, 0.03, 0.02).color))
        // Large highlights are what makes the eyes alive.
        context.fill(disc(-radius * 0.34, -radius * 0.30, radius * 0.30), with: .color(.white))
        context.fill(disc(radius * 0.40, radius * 0.34, radius * 0.15), with: .color(.white.opacity(0.85)))
        context.fill(disc(-radius * 0.05, radius * 0.62, radius * 0.09), with: .color(.white.opacity(0.6)))
    }

    private static func brow(_ pose: LemePose, _ side: CGFloat, _ context: GraphicsContext) {
        // One brow goes higher than the other while thinking.
        let lift = pose.brow * (side > 0 ? 9 : 4)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { p(200 + side * (47 + x), 182 + y - lift) }
        let shape = Path { path in
            path.move(to: at(-27, -37))
            path.addCurve(to: at(14, -52), control1: at(-14, -46), control2: at(2, -52))
            path.addQuadCurve(to: at(40, -34), control: at(29, -51))
            path.addQuadCurve(to: at(12, -44.5), control: at(27, -44))
            path.addCurve(to: at(-26, -31), control1: at(0, -44), control2: at(-14, -38))
            path.addQuadCurve(to: at(-27, -37), control: at(-28.5, -34))
        }
        context.fill(shape, with: .linearGradient(Gradient(colors: [brown.alpha(0.40), root.mix(brown, 0.55).alpha(0.92)]), startPoint: at(-28, -34), endPoint: at(16, -48)))
        for index in 0..<16 {
            let t = CGFloat(index) / 15
            let x = -26 + t * 56, y = -30 - sin(min(t * 1.25, 1) * .pi / 2) * 15 + max(t - 0.75, 0) * 28
            context.fill(taper(at(x, y), at(x + 2, y - 5), at(x + 7, y - 7 + t * 5), 1.3), with: .color(root.alpha(0.45)))
        }
    }

    private static func mouth(_ pose: LemePose, _ context: GraphicsContext) {
        let wide = pose.smile, open = pose.mouth, y: CGFloat = 246
        // The folds from the nose to the corners come with the smile.
        let laugh = Double(min(max((wide - 20) / 12, 0), 1))
        for side in [CGFloat(-1), 1] {
            let fold = Path { path in
                path.move(to: p(200 + side * 25, 228))
                path.addQuadCurve(to: p(200 + side * (wide + 10), 253), control: p(200 + side * (wide + 8), 236))
            }
            for (width, alpha) in [(CGFloat(5), 0.06), (3, 0.07), (1.4, 0.06)] { context.stroke(fold, with: .color(deep.alpha(alpha * laugh)), style: round(width)) }
        }
        // The curve of the smile, and how far the corners reach up.
        let sag: CGFloat = 5 + (wide - 18) * 0.12
        func at(_ x: CGFloat, _ dy: CGFloat) -> CGPoint { p(200 + x, y + dy - pose.smirk * x * 0.16) }
        let thick: CGFloat = 8.5
        let inside = Path { path in
            path.move(to: at(-wide, 0))
            path.addQuadCurve(to: at(wide, 0), control: at(0, sag * 2))
            path.addCurve(to: at(-wide, 0), control1: at(wide * 0.62, sag + open * 1.34), control2: at(-wide * 0.62, sag + open * 1.34))
        }
        let lips = Path { path in
            path.move(to: at(-wide - 3.5, -1.5))
            path.addCurve(to: at(-6, sag - thick), control1: at(-wide * 0.62, sag - thick * 0.75), control2: at(-12, sag - thick - 1))
            path.addQuadCurve(to: at(6, sag - thick), control: at(0, sag - thick + 3.6))
            path.addCurve(to: at(wide + 3.5, -1.5), control1: at(12, sag - thick - 1), control2: at(wide * 0.62, sag - thick * 0.75))
            path.addCurve(to: at(-wide - 3.5, -1.5), control1: at(wide * 0.70, sag + open * 1.34 + thick * 1.75), control2: at(-wide * 0.70, sag + open * 1.34 + thick * 1.75))
        }
        context.fill(lips.offsetBy(dx: 0, dy: 1.6), with: .color(deep.alpha(0.30)))
        context.fill(lips, with: linear([(lip.mix(deep, 0.12), 0), (lip, 0.4), (lipLight, 1)], at(0, sag - thick), at(0, sag + open + thick)))
        if open > 0.8 {
            context.fill(inside, with: linear([(Tone(0.30, 0.07, 0.09), 0), (Tone(0.50, 0.13, 0.16), 1)], at(0, 0), at(0, sag + open)))
            var clipped = context
            clipped.clip(to: inside)
            spotTongue(clipped, at(0, sag + open + 3))
            let teeth = Path { path in
                path.move(to: at(-wide, -4))
                path.addLine(to: at(wide, -4))
                path.addLine(to: at(wide, 1))
                path.addQuadCurve(to: at(-wide, 1), control: at(0, sag * 2 + min(open * 0.62, 9) * 2))
                path.closeSubpath()
            }
            clipped.fill(teeth, with: linear([(Tone(0.93, 0.90, 0.88), 0), (Tone(1, 1, 0.99), 0.6)], at(0, 0), at(0, sag + 8)))
            for x in [CGFloat(-17), -10.5, -4.8, 0, 4.8, 10.5, 17] where abs(x) < wide - 6 {
                clipped.stroke(Path { path in
                    path.move(to: at(x, 1))
                    path.addLine(to: at(x * 1.02, sag + min(open * 0.62, 9)))
                }, with: .color(Tone(0.80, 0.74, 0.72).alpha(0.55)), style: round(0.7))
            }
        } else {
            context.stroke(Path { path in
                path.move(to: at(-wide - 1, -0.5))
                path.addQuadCurve(to: at(wide + 1, -0.5), control: at(0, sag * 2))
            }, with: .color(deep.mix(lip, 0.3).color), style: round(1.6))
        }
        // Gloss.
        let gloss = Path { path in
            path.move(to: at(-wide * 0.34, sag + open + thick * 0.46))
            path.addQuadCurve(to: at(wide * 0.20, sag + open + thick * 0.55), control: at(-wide * 0.05, sag + open + thick * 0.72))
        }
        context.stroke(gloss, with: .color(.white.opacity(0.75)), style: round(2.3))
        context.stroke(Path { path in
            path.move(to: at(-9, sag - thick * 0.62))
            path.addLine(to: at(-4.5, sag - thick * 0.66))
        }, with: .color(.white.opacity(0.6)), style: round(1.6))
        for side in [CGFloat(-1), 1] {
            context.fill(Path(ellipseIn: CGRect(x: at(side * (wide + 4.5), -1.5).x - 1.7, y: at(side * (wide + 4.5), -1.5).y - 1.7, width: 3.4, height: 3.4)), with: .color(deep.alpha(0.42)))
        }
    }

    private static func spotTongue(_ context: GraphicsContext, _ at: CGPoint) { spot(context, at.x, at.y, 17, 8, Tone(0.93, 0.45, 0.48), 0.95) }

    // MARK: Hands

    /// A finger: a rounded tube with light along one side.
    private static func finger(_ context: GraphicsContext, _ from: CGPoint, _ to: CGPoint, _ width: CGFloat, rim: Bool = true) {
        let tube = Path { path in
            path.move(to: from)
            path.addLine(to: to)
        }
        if rim { context.stroke(tube, with: .color(deep.alpha(0.55)), style: round(width + 1.6)) }
        context.stroke(tube, with: linear([(skin.mix(tan, 0.4), 0), (skin.mix(glow, 0.25), 1)], from, to), style: round(width))
        let dx = to.x - from.x, dy = to.y - from.y, length = max(hypot(dx, dy), 0.1)
        let side = p(dy / length * width * 0.18, -dx / length * width * 0.18)
        let light = Path { path in
            path.move(to: p(from.x + dx * 0.15 + side.x, from.y + dy * 0.15 + side.y))
            path.addLine(to: p(to.x + side.x, to.y + side.y))
        }
        context.stroke(light, with: .color(glow.alpha(0.75)), style: round(width * 0.32))
    }

    private static func nail(_ context: GraphicsContext, _ at: CGPoint, _ angle: Double, _ size: CGFloat) {
        var context = context
        context.translateBy(x: at.x, y: at.y)
        context.rotate(by: .degrees(angle))
        context.fill(Path(roundedRect: CGRect(x: -size, y: -size * 0.68, width: size * 2, height: size * 1.36), cornerRadius: size * 0.66), with: .color(Tone(0.99, 0.82, 0.80).color))
        context.fill(Path(roundedRect: CGRect(x: -size * 0.5, y: -size * 0.42, width: size, height: size * 0.34), cornerRadius: size * 0.17), with: .color(.white.opacity(0.8)))
    }

    private static func arm(_ context: GraphicsContext, _ path: Path, _ from: CGPoint, _ to: CGPoint) {
        context.stroke(path, with: .color(.white.opacity(0.9)), style: round(5))
        context.fill(path, with: linear([(skin.mix(glow, 0.35), 0), (skin, 0.45), (tan, 1)], from, to))
    }

    /// The paper cup, held from the side.
    private static func cupHand(_ context: GraphicsContext) {
        let forearm = Path { path in
            path.move(to: p(40, 412))
            path.addCurve(to: p(92, 340), control1: p(52, 384), control2: p(74, 356))
            path.addLine(to: p(116, 366))
            path.addCurve(to: p(88, 412), control1: p(104, 380), control2: p(94, 396))
            path.closeSubpath()
        }
        arm(context, forearm, p(56, 368), p(98, 396))
        let palm = Path { path in
            path.move(to: p(86, 346))
            path.addCurve(to: p(116, 322), control1: p(90, 330), control2: p(102, 320))
            path.addLine(to: p(138, 356))
            path.addCurve(to: p(108, 374), control1: p(134, 372), control2: p(118, 380))
            path.closeSubpath()
        }
        arm(context, palm, p(92, 326), p(120, 376))
        let cup = Path { path in
            path.move(to: p(108, 306))
            path.addLine(to: p(154, 306))
            path.addLine(to: p(147, 366))
            path.addQuadCurve(to: p(115, 366), control: p(131, 373))
            path.closeSubpath()
        }
        context.stroke(cup, with: .color(.white), style: round(5))
        context.fill(cup, with: linear([(Tone(0.86, 0.85, 0.88), 0), (Tone(1, 1, 1), 0.35), (Tone(0.97, 0.96, 0.98), 0.65), (Tone(0.80, 0.79, 0.84), 1)], p(108, 330), p(154, 330)))
        let rim = Path(ellipseIn: CGRect(x: 106, y: 299, width: 50, height: 14))
        context.fill(rim, with: .color(.white))
        context.stroke(rim, with: .color(Tone(0.78, 0.77, 0.82).color), style: round(1))
        context.fill(Path(ellipseIn: CGRect(x: 110, y: 302, width: 42, height: 9)), with: .color(Tone(0.88, 0.87, 0.91).color))
        context.fill(heart(141, 326, 7.5), with: .color(Tone(0.90, 0.20, 0.50).color))
        for (index, y) in [CGFloat(332), 342, 352, 361].enumerated() {
            let reach: CGFloat = [139, 142, 140, 134][index]
            finger(context, p(104, y - 1), p(reach, y + 1.5), 9.6)
            nail(context, p(reach + 0.5, y + 1.3), 5, 3.4)
        }
    }

    private static func heart(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat) -> Path {
        Path { path in
            path.move(to: p(x, y + size * 0.9))
            path.addCurve(to: p(x, y - size * 0.35), control1: p(x - size * 1.7, y - size * 0.15), control2: p(x - size * 0.7, y - size * 1.35))
            path.addCurve(to: p(x, y + size * 0.9), control1: p(x + size * 0.7, y - size * 1.35), control2: p(x + size * 1.7, y - size * 0.15))
        }
    }

    /// The V sign, with a black watch at the wrist.
    private static func signHand(_ context: GraphicsContext) {
        var context = context
        context.translateBy(x: -8, y: -20)
        let forearm = Path { path in
            path.move(to: p(290, 440))
            path.addCurve(to: p(303, 358), control1: p(299, 392), control2: p(303, 374))
            path.addLine(to: p(334, 358))
            path.addCurve(to: p(350, 440), control1: p(335, 384), control2: p(343, 412))
            path.closeSubpath()
        }
        arm(context, forearm, p(300, 380), p(342, 392))
        // The rims first, so that the hand is one shape.
        for (from, to, width) in [(p(311, 322), p(300, 268), CGFloat(13)), (p(326, 322), p(350, 274), 13)] {
            context.stroke(Path { path in
                path.move(to: from)
                path.addLine(to: to)
            }, with: .color(.white.opacity(0.95)), style: round(width + 6))
        }
        finger(context, p(326, 326), p(350, 274), 13)
        finger(context, p(311, 326), p(300, 268), 13)
        let palm = Path { path in
            path.move(to: p(302, 322))
            path.addCurve(to: p(337, 320), control1: p(312, 313), control2: p(328, 312))
            path.addCurve(to: p(335, 362), control1: p(348, 332), control2: p(344, 350))
            path.addLine(to: p(303, 362))
            path.addCurve(to: p(302, 322), control1: p(293, 350), control2: p(293, 334))
        }
        context.stroke(palm, with: .color(.white.opacity(0.9)), style: round(4))
        context.fill(palm, with: linear([(skin.mix(glow, 0.45), 0), (skin, 0.5), (skin.mix(tan, 0.7), 1)], p(304, 316), p(338, 364)))
        for (from, to) in [(p(311, 330), p(309, 316)), (p(326, 330), p(332, 314))] {
            context.stroke(Path { path in
                path.move(to: from)
                path.addLine(to: to)
            }, with: linear([(skin.mix(glow, 0.3), 0), (skin.mix(glow, 0.1), 1)], from, to), style: round(11.5))
        }
        // Two folded fingers under the thumb.
        finger(context, p(339, 325), p(332, 339), 10.5)
        finger(context, p(341, 339), p(333, 350), 9.5)
        finger(context, p(303, 349), p(327, 337), 11.5)
        nail(context, p(328, 336.5), -27, 4)
        let watch = Path { path in
            path.move(to: p(300, 366))
            path.addQuadCurve(to: p(338, 366), control: p(319, 372))
            path.addLine(to: p(339, 380))
            path.addQuadCurve(to: p(299, 380), control: p(319, 387))
            path.closeSubpath()
        }
        context.fill(watch, with: linear([(Tone(0.32, 0.32, 0.36), 0), (black, 0.4), (Tone(0.04, 0.04, 0.05), 1)], p(300, 366), p(338, 384)))
        let screen = Path(roundedRect: CGRect(x: 309, y: 362, width: 21, height: 25), cornerRadius: 6)
        context.fill(screen, with: .color(Tone(0.03, 0.03, 0.04).color))
        context.stroke(screen, with: .color(Tone(0.45, 0.45, 0.50).color), style: round(1.2))
        context.stroke(Path { path in
            path.addArc(center: p(319.5, 374.5), radius: 6, startAngle: .degrees(-90), endAngle: .degrees(150), clockwise: false)
        }, with: .color(Tone(0.98, 0.32, 0.56).color), style: round(2))
    }
}
