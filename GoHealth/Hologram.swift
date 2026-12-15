import SwiftUI
import simd

/**
 What the two holograms on Aktivitet share: the body under Fysisk aktivitet and the brain under Återhämtning and
 Grounding. A turn that runs by itself, by a finger or towards a chosen part; a camera from model to screen; thousands of
 dots drawn as a few dozen fills; and a pause while the hologram is out of sight.
 */

/// The magenta of the avatar on Hem, and the colours every hologram uses.
enum HologramPalette {
    static let accent = SIMD3<Float>(0.73, 0.20, 0.47)
    static let grey = SIMD3<Float>(0.30, 0.31, 0.36)

    static func color(_ rgb: SIMD3<Float>) -> Color {
        Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
    }
}

/// The turn about the vertical axis: slowly by itself, by a finger, or towards a chosen part.
struct HologramSpin {
    var yaw: Float = 0.55
    var since = Date()
    var turn: (from: Float, to: Float, start: Date)?
    /// About twenty seconds a full turn.
    static let speed: Float = 0.3

    func value(at date: Date, auto: Bool) -> Float {
        if let turn {
            let k = Float(min(max(date.timeIntervalSince(turn.start) / 1.1, 0), 1))
            return turn.from + (turn.to - turn.from) * k * k * (3 - 2 * k)
        }
        return auto ? yaw + Float(date.timeIntervalSince(since)) * Self.speed : yaw
    }

    mutating func hold(at date: Date, auto: Bool) {
        yaw = value(at: date, auto: auto)
        since = date
        turn = nil
    }

    mutating func set(_ value: Float, at date: Date) {
        yaw = value
        since = date
        turn = nil
    }

    /// Turns the shortest way to `target`.
    mutating func turn(to target: Float, at date: Date, auto: Bool) {
        let now = value(at: date, auto: auto)
        let to = now + (target - now).remainder(dividingBy: 2 * .pi)
        turn = (now, to, date)
        yaw = to
        since = date
    }
}

/// From the model to the screen: a turn, a tilt from above and perspective, fitting the model from `bottom` to `top`.
struct HologramCamera {
    let center: CGPoint
    let focal: Float
    let distance: Float
    let middle: Float
    let yaw: (sin: Float, cos: Float)
    let pitch: (sin: Float, cos: Float)
    let scale: Float

    init(size: CGSize, top: Float, bottom: Float, distance: Float, yaw: Float, pitch: Float, scale: Float = 1,
         fill: Float = 0.9) {
        self.distance = distance
        middle = (top + bottom) / 2
        focal = Float(size.height) * fill / (top - bottom) * distance
        center = CGPoint(x: size.width / 2, y: size.height / 2)
        self.yaw = (sin(yaw), cos(yaw))
        self.pitch = (sin(pitch), cos(pitch))
        self.scale = scale
    }

    func rotate(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let x = p.x * yaw.cos + p.z * yaw.sin
        let z = -p.x * yaw.sin + p.z * yaw.cos
        return SIMD3(x, p.y * pitch.cos - z * pitch.sin, p.y * pitch.sin + z * pitch.cos)
    }

    /// The point on screen, and the turned position for depth and light.
    func project(_ p: SIMD3<Float>) -> (CGPoint, SIMD3<Float>) {
        var q = p
        q.y -= middle
        q *= scale
        let r = rotate(q)
        let perspective = focal / (distance - r.z)
        return (CGPoint(x: center.x + CGFloat(r.x * perspective), y: center.y - CGFloat(r.y * perspective)), r)
    }
}

/// Thousands of dots as a few dozen fills: grouped by colour, by one of fourteen strengths and by one of four sizes.
struct DotBatch {
    private var paths: [Int: Path] = [:]
    let unit: Float

    init(unit: Float) { self.unit = unit }

    mutating func add(_ point: CGPoint, color: Int, alpha: Float, size: Int) {
        guard alpha > 0.015 else { return }
        let level = min(Int(alpha * 14), 13)
        let key = (color * 16 + level) * 4 + size
        let radius = CGFloat([0.62, 0.85, 1.05, 1.5][size] * unit)
        paths[key, default: Path()].addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius,
                                                         width: radius * 2, height: radius * 2))
    }

    func fill(_ context: GraphicsContext, palette: [SIMD3<Float>]) {
        for (key, path) in paths {
            let alpha = Double((key / 4) % 16) / 14 + 0.035
            context.fill(path, with: .color(HologramPalette.color(palette[key / 64]).opacity(min(alpha, 1))))
        }
    }
}

/// Where a label sits beside the hologram, and the line from it to the part it names.
enum HologramLabel {
    static func slot(left: Bool, at fraction: CGFloat, in size: CGSize) -> CGRect {
        let width: CGFloat = min(112, size.width * 0.31), height: CGFloat = 34
        let x: CGFloat = left ? 4 : size.width - width - 4
        return CGRect(x: x, y: size.height * fraction - height / 2, width: width, height: height)
    }

    static func line(from slot: CGRect, in size: CGSize, to target: CGPoint, behind: Bool, color: Color, opacity: Double,
                     chosen: Bool, context: GraphicsContext) {
        let onLeft = slot.minX < size.width / 2
        let start = CGPoint(x: onLeft ? slot.maxX + 2 : slot.minX - 2, y: slot.midY)
        let elbow = CGPoint(x: start.x + (onLeft ? 14 : -14), y: start.y)
        var path = Path()
        path.move(to: start)
        path.addLine(to: elbow)
        path.addLine(to: target)
        context.stroke(path, with: .color(color.opacity(opacity)),
                       style: StrokeStyle(lineWidth: chosen ? 1.2 : 0.8, dash: behind ? [2, 2] : []))
        let ring = CGFloat(chosen ? 4.5 : 3)
        context.stroke(Path(ellipseIn: CGRect(x: target.x - ring, y: target.y - ring, width: ring * 2, height: ring * 2)),
                       with: .color(color.opacity(min(opacity + 0.2, 1))), lineWidth: 1)
    }

    /// The scan line, as on Hem.
    static func scan(at point: CGPoint, half: CGFloat, context: GraphicsContext) {
        let accent = HologramPalette.color(HologramPalette.accent)
        let line = Path(CGRect(x: point.x - half, y: point.y - 0.6, width: half * 2, height: 1.2))
        context.fill(line, with: .linearGradient(
            Gradient(colors: [accent.opacity(0), accent.opacity(0.75), accent.opacity(0)]),
            startPoint: CGPoint(x: point.x - half, y: point.y), endPoint: CGPoint(x: point.x + half, y: point.y)))
        let band = Path(CGRect(x: point.x - half, y: point.y - 10, width: half * 2, height: 20))
        context.fill(band, with: .radialGradient(Gradient(colors: [accent.opacity(0.1), accent.opacity(0)]),
                                                 center: point, startRadius: 0, endRadius: half))
    }

    /// A soft glow behind a lit part.
    static func glow(at point: CGPoint, radius: CGFloat, color: Color, strength: Double, context: GraphicsContext) {
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [color.opacity(strength), color.opacity(0)]), center: point, startRadius: 0, endRadius: radius))
    }
}

extension View {
    /// Tells whether the view is on screen: in the visible part of its scroll view and not covered by a pushed page.
    func onScreen(_ visible: Binding<Bool>) -> some View {
        modifier(OnScreen(visible: visible))
    }
}

private struct OnScreen: ViewModifier {
    @Binding var visible: Bool
    @State private var appeared = false
    @State private var inView = true

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { proxy in
                guard let viewport = proxy.bounds(of: .scrollView) else { return true }
                return viewport.intersects(CGRect(origin: .zero, size: proxy.size))
            } action: { value in
                inView = value
                visible = appeared && inView
            }
            .onAppear {
                appeared = true
                visible = inView
            }
            .onDisappear {
                appeared = false
                visible = false
            }
    }
}

/// A label beside a hologram: the part's name and how far it has come, a tap to turn to it.
struct HologramTag: View {
    let title: String
    let status: String
    let color: Color
    /// Lit, or with something to say: coloured rather than grey.
    let active: Bool
    let chosen: Bool
    /// Full and glowing.
    var done = false
    /// The status in red, as the amygdala's alarm.
    var alarm = false
    let alignment: HorizontalAlignment
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: alignment, spacing: 1) {
                Text(title.uppercased())
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(active ? color : Color.secondary)
                Text(status)
                    .font(.system(size: 9.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(alarm ? Color(red: 0.85, green: 0.2, blue: 0.2) : .secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(.white.opacity(chosen ? 1 : 0.82), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(active || chosen ? color.opacity(chosen ? 0.9 : 0.4) : GoalStyle.hairline,
                                  lineWidth: chosen ? 1.5 : 1)
            }
            .shadow(color: color.opacity(done ? 0.25 : 0), radius: 6)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
