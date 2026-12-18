import Foundation
import simd

/**
 How a hologram on Aktivitet is seen. It stands still in its resting pose, and turns, centres and comes closer when a
 part is chosen on its label. Foundation and simd only, so the tests can check with swiftc that each part ends up in
 the middle.
 */
struct HologramPose: Equatable {
    /// The turn about the vertical axis, in radians.
    var yaw: Float
    /// The point of the model in the middle of the picture.
    var center: SIMD3<Float>
    /// 1 shows the whole model.
    var zoom: Float
}

/// From the model to the screen: a turn, a tilt from above and perspective.
struct HologramCamera {
    let size: CGSize
    let focal: Float
    let distance: Float
    let pose: HologramPose
    private let yaw: (sin: Float, cos: Float)
    private let pitch: (sin: Float, cos: Float)

    /// `height` is the model's, which fills `fill` of the picture's height at a zoom of 1.
    init(size: CGSize, height: Float, distance: Float, pose: HologramPose, pitch: Float, fill: Float = 0.9) {
        self.size = size
        self.distance = distance
        self.pose = pose
        focal = Float(size.height) * fill / height * distance * pose.zoom
        yaw = (sin(pose.yaw), cos(pose.yaw))
        self.pitch = (sin(pitch), cos(pitch))
    }

    func rotate(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let x = p.x * yaw.cos + p.z * yaw.sin
        let z = -p.x * yaw.sin + p.z * yaw.cos
        return SIMD3(x, p.y * pitch.cos - z * pitch.sin, p.y * pitch.sin + z * pitch.cos)
    }

    /// The point on screen, and the turned position for depth and light.
    func project(_ p: SIMD3<Float>) -> (CGPoint, SIMD3<Float>) {
        let r = rotate(p - pose.center)
        let perspective = focal / (distance - r.z)
        return (CGPoint(x: size.width / 2 + CGFloat(r.x * perspective),
                        y: size.height / 2 - CGFloat(r.y * perspective)), r)
    }

    /// Screen points to a model unit at depth `z`.
    func scale(at z: Float) -> Float { focal / (distance - z) }

    /// 1 in the picture and 0 at its edge, so a model that is closer than the picture is wide fades out instead of
    /// being cut off. Always 1 when the whole model shows.
    func visibility(_ point: CGPoint) -> Float {
        let closeness = min(max((pose.zoom - 1) * 4, 0), 1)
        guard closeness > 0 else { return 1 }
        let edge = min(min(point.x, size.width - point.x), min(point.y, size.height - point.y))
        return 1 - closeness * (1 - min(max(Float(edge) / 34, 0), 1))
    }
}
