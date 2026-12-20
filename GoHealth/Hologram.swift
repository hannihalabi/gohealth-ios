import SwiftUI
import simd

/**
 What the two holograms on Aktivitet share: the heart and the lungs under Fysisk aktivitet and the brain under
 Återhämtning and Grounding. Thousands of dots drawn as a few dozen fills; a picture of the model that is worked out once
 for each pose; the labels beside it; and a rest while the hologram is out of sight.

 What does not move by itself is worked out again only while the pose changes. Frame by frame only the heartbeat, the
 breath and the nerve signals are drawn.
 */

/// The magenta of the avatar on Hem, and the colours every hologram uses.
enum HologramPalette {
    static let accent = SIMD3<Float>(0.73, 0.20, 0.47)
    static let grey = SIMD3<Float>(0.30, 0.31, 0.36)

    static func color(_ rgb: SIMD3<Float>) -> Color {
        Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
    }
}

/// Builds both models off the main thread, so neither is built when its tab is opened.
enum HologramModels {
    static func prepare() async {
        await Task.detached(priority: .utility) {
            _ = HeartModel.shared
            _ = BrainModel.shared
        }.value
    }
}

/// SwiftUI runs the camera from one pose to the next.
extension HologramPose: VectorArithmetic {
    static let zero = HologramPose(yaw: 0, center: .zero, zoom: 0)

    static func + (a: HologramPose, b: HologramPose) -> HologramPose {
        HologramPose(yaw: a.yaw + b.yaw, center: a.center + b.center, zoom: a.zoom + b.zoom)
    }

    static func - (a: HologramPose, b: HologramPose) -> HologramPose {
        HologramPose(yaw: a.yaw - b.yaw, center: a.center - b.center, zoom: a.zoom - b.zoom)
    }

    mutating func scale(by factor: Double) {
        let k = Float(factor)
        yaw *= k
        center *= k
        zoom *= k
    }

    var magnitudeSquared: Double { Double(yaw * yaw + simd_length_squared(center) + zoom * zoom) }

    /// The turn to a part, or back.
    static let turn = Animation.smooth(duration: 0.8)
}

/// Dots of one colour and strength, drawn at once.
struct HologramFill {
    let path: Path
    let color: Color
}

extension GraphicsContext {
    func fill(_ dots: [HologramFill]) {
        for dot in dots { fill(dot.path, with: .color(dot.color)) }
    }
}

/// Thousands of dots as a few dozen fills: grouped by colour, by one of fourteen strengths and by one of four sizes.
struct DotBatch {
    private var paths: [Path]
    private let radii: [CGFloat]

    /// `unit` is a point on screen at the hologram's usual size; the dots grow a little when it is seen up close.
    init(colors: Int, unit: Float, zoom: Float = 1) {
        paths = Array(repeating: Path(), count: colors * 64)
        radii = [0.62, 0.85, 1.05, 1.5].map { CGFloat($0 * unit * (1 + (zoom - 1) * 0.5)) }
    }

    /// Dots of the given sizes, in points on screen.
    init(colors: Int, radii: [Float]) {
        paths = Array(repeating: Path(), count: colors * 64)
        self.radii = radii.map { CGFloat($0) }
    }

    mutating func add(_ point: CGPoint, color: Int, alpha: Float, size: Int) {
        guard alpha > 0.015 else { return }
        let level = min(Int(alpha * 14), 13)
        let radius = radii[size]
        paths[(color * 16 + level) * 4 + size].addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius,
                                                                    width: radius * 2, height: radius * 2))
    }

    func fills(_ palette: [SIMD3<Float>]) -> [HologramFill] {
        paths.indices.filter { !paths[$0].isEmpty }.map { key in
            let alpha = Double((key / 4) % 16) / 14 + 0.035
            return HologramFill(path: paths[key], color: HologramPalette.color(palette[key / 64]).opacity(min(alpha, 1)))
        }
    }
}

/// The last picture worked out, for both layers and every frame until the pose or the values change.
final class HologramCache<Key: Equatable, Picture>: @unchecked Sendable {
    private let lock = NSLock()
    private var last: (key: Key, picture: Picture)?

    func picture(_ key: Key, _ make: () -> Picture) -> Picture {
        lock.withLock {
            if let last, last.key == key { return last.picture }
            let picture = make()
            last = (key, picture)
            return picture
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
                     chosen: Bool, halo: Bool = false, context: GraphicsContext) {
        let onLeft = slot.minX < size.width / 2
        let start = CGPoint(x: onLeft ? slot.maxX + 2 : slot.minX - 2, y: slot.midY)
        // The bend comes before the part, so the line never turns back.
        let reach = min(max(onLeft ? target.x - start.x : start.x - target.x, 0), 14)
        let elbow = CGPoint(x: start.x + (onLeft ? reach : -reach), y: start.y)
        var path = Path()
        path.move(to: start)
        path.addLine(to: elbow)
        path.addLine(to: target)
        let width: CGFloat = chosen ? 1.2 : 0.8, ring: CGFloat = chosen ? 4.5 : 3
        let end = Path(ellipseIn: CGRect(x: target.x - ring, y: target.y - ring, width: ring * 2, height: ring * 2))
        // A white edge, so it shows on a part of its own colour.
        if halo {
            context.stroke(path, with: .color(.white.opacity(chosen ? 0.8 : 0.45)), lineWidth: width + 1.4)
            context.fill(end, with: .color(.white.opacity(0.9)))
            context.stroke(end, with: .color(.white.opacity(0.9)), lineWidth: 3)
        }
        context.stroke(path, with: .color(color.opacity(opacity)),
                       style: StrokeStyle(lineWidth: width, dash: behind ? [2, 2] : []))
        context.stroke(end, with: .color(color.opacity(min(opacity + 0.2, 1))), lineWidth: 1)
    }

    /// A soft glow behind a lit part.
    static func glow(at point: CGPoint, radius: CGFloat, color: Color, strength: Double, context: GraphicsContext) {
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [color.opacity(strength), color.opacity(0)]), center: point, startRadius: 0, endRadius: radius))
    }
}

extension View {
    /// Tells whether the view is on screen: in the visible part of its scroll view, not covered by a pushed page and
    /// not on a tab behind another.
    func onScreen(_ visible: Binding<Bool>) -> some View {
        modifier(OnScreen(visible: visible))
    }
}

private struct OnScreen: ViewModifier {
    @Binding var visible: Bool
    @Environment(\.isFrontTab) private var isFrontTab
    @State private var appeared = false
    @State private var inView = true

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { proxy in
                guard let viewport = proxy.bounds(of: .scrollView) else { return true }
                return viewport.intersects(CGRect(origin: .zero, size: proxy.size))
            } action: { inView = $0 }
            .onAppear { appeared = true }
            .onDisappear { appeared = false }
            .onChange(of: appeared && inView && isFrontTab, initial: true) { _, value in visible = value }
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
