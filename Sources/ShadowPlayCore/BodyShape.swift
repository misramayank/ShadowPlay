import Foundation
import simd

/// Tells hands and arms from the rest of a body, in the camera picture.
/// Points are in picture heights, y down. Missing joints are nil.
public struct BodyShape: Sendable {
    public var neck, hips: SIMD2<Double>
    public var head: SIMD2<Double>?
    /// Elbow, wrist and fingertips for each arm that can be seen.
    public var arms: [(elbow: SIMD2<Double>?, wrist: SIMD2<Double>, hand: SIMD2<Double>)]

    public init(neck: SIMD2<Double>, hips: SIMD2<Double>, head: SIMD2<Double>?,
                arms: [(elbow: SIMD2<Double>?, wrist: SIMD2<Double>, hand: SIMD2<Double>)]) {
        self.neck = neck; self.hips = hips; self.head = head; self.arms = arms
    }

    var torso: Double { max(0.02, simd_distance(neck, hips)) }

    public func distance(to p: SIMD2<Double>) -> Double { Self.distance(p, neck, hips) }

    public func isArm(_ p: SIMD2<Double>) -> Bool {
        let t = torso
        // A forearm or hand counts wherever it is, even in front of the head.
        for a in arms {
            if Self.distance(p, a.wrist, a.hand) < t * 0.24 { return true }
            if let elbow = a.elbow, Self.distance(p, elbow, a.wrist) < t * 0.2 { return true }
        }
        // Small children have big heads.
        let up = simd_normalize(neck - hips)
        if simd_distance(p, head ?? neck + up * t * 0.5) < t * 0.62 { return false }
        if Self.distance(p, neck, hips) < t * 0.5 { return false }
        // Hips and legs.
        if p.y > hips.y - t * 0.1, abs(p.x - hips.x) < t * 0.75 { return false }
        // Something else sticking out is most likely an arm that wasn't recognised.
        return arms.count < 2 && distance(to: p) < t * 1.9
    }

    static func distance(_ p: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let ab = b - a, l = simd_length_squared(ab)
        let s = l > 0 ? min(1, max(0, simd_dot(p - a, ab) / l)) : 0
        return simd_distance(p, a + ab * s)
    }
}
