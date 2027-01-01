import Foundation
import simd

/// Notices that the phone was turned after the wall was scanned, which puts every shadow in the wrong place.
public struct PhoneWatch: Sendable {
    public enum Tuning {
        /// One degree is about 6 cm on a wall 3.4 m away.
        public static let degrees = 1.0
        /// A tap shakes the phone but it settles back, so wait this long.
        public static let settle = 1.0
        /// Slower turning than this, in radians a second, is sensor drift.
        static let drift = 0.03
    }

    /// Stays true until the next scan.
    public private(set) var moved = false
    /// How far the phone points from where it did at the scan.
    public var degrees: Double { max(tilted, turned) }
    public private(set) var tilted = 0.0
    public var turned: Double { abs(yaw) * 180 / .pi }
    private var start: SIMD3<Double>?
    private var yaw = 0.0, lastTime = 0.0, since: Double?

    public init() {}

    /// `down` is gravity and `rate` the turning speed in radians a second, both in the phone's own axes.
    public mutating func add(down: SIMD3<Double>, rate: SIMD3<Double>, time: Double) {
        guard simd_length(down) > 0.1, time > lastTime else { return }
        let down = simd_normalize(down), dt = min(time - lastTime, 0.1)
        defer { lastTime = time }
        guard let start else { self.start = down; return }
        // Gravity shows tilting but not turning left or right, so add that up from the gyroscope.
        // Small errors add up too, so let it fade over a minute; a real nudge is noticed long before that.
        yaw *= exp(-dt / 60)
        if simd_length(rate) > Tuning.drift { yaw += simd_dot(rate, down) * dt }
        tilted = atan2(simd_length(simd_cross(start, down)), simd_dot(start, down)) * 180 / .pi
        guard degrees > Tuning.degrees else { since = nil; return }
        if since == nil { since = time }
        if time - since! >= Tuning.settle { moved = true }
    }
}
