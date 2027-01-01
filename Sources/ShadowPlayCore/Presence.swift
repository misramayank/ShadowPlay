import Foundation

/// Tells when nobody has been in front of the wall for a while, so tracking can slow down and save power.
public struct Presence: Sendable {
    public enum Tuning {
        public static let patience = 10.0
        /// A still shadow, such as a cushion left in view, is not a person. This many points must come or go.
        static let change = 5
    }

    public private(set) var resting = false
    private var lastSeen: Double?
    private var level = 0

    public init() {}

    /// `shadow` is the number of shadow points, `bodies` the number of people recognised.
    public mutating func add(shadow: Int, bodies: Int, time: Double) {
        if bodies > 0 || abs(shadow - level) >= Tuning.change || lastSeen == nil {
            lastSeen = time
            level = shadow
        }
        resting = time - lastSeen! > Tuning.patience
    }
}
