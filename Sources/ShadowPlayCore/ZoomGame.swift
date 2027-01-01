import Foundation
import GameCore
import simd

public enum ZoomEvent: Sendable, Equatable { case whizzed, leapt(VehicleKind), rush }

/// Cars whizz across on three roads. One that meets his shadow leaps over it and boosts away. There is no way to lose.
/// Lengths are in picture heights and times in seconds.
public struct ZoomGame: Sendable {
    public enum Tuning {
        /// Where the wheels are, top road first. All within his reach.
        public static let roads = [0.54, 0.75, 0.96]
        /// Everything starts slow enough to catch, gets faster with each leap, and eases off when he misses for a while.
        public static let slowest = 0.5, fastest = 1.1, faster = 0.025, easeAfter = 7.0, ease = 0.04
        static let every = 0.85, most = 5
        static let rushEvery = 0.32, mostInRush = 9
        /// Leaps that fill the bar, and how long the rush of cars lasts.
        public static let goal = 12, rushLength = 7.0
        static let leap = 1.0, gravity = 2.6, boost = 1.5
        /// Extra reach around a car, because a fast one is hard to touch.
        static let forgiveness = 0.035
        static let edge = 0.3
    }

    public struct Car: Sendable, Identifiable {
        public var id: Int
        public var kind: VehicleKind
        public var road: Int
        public var x: Double
        /// Negative when driving right to left.
        public var speed: Double
        public internal(set) var hop = 0.0
        var hopSpeed = 0.0
        public internal(set) var boosted = false
        var touching = false
        var height: Double { kind.width * (kind.isRacer ? 0.46 : 0.68) }
        public var centre: SIMD2<Double> { [x, Tuning.roads[road] - height / 2 - hop] }
        /// 0...1 through a leap, for one whole flip.
        public var flip: Double { hop > 0 ? min(1, max(0, (Tuning.leap - hopSpeed) / (2 * Tuning.leap))) : 0 }
    }

    public private(set) var cars: [Car] = []
    public private(set) var leaps = 0
    public private(set) var pace = Tuning.slowest
    public private(set) var rushLeft = 0.0
    public var calm = false
    private var points = 0
    private var sinceLeap = 0.0
    private var untilCar = 0.3
    private var nextID = 0
    private var goesLeft = [false, true, false]
    private var lastUsed = [0, 0, 0]
    private var bag: [VehicleKind] = []
    private var rng: SeededRNG

    public init(seed: UInt64) { rng = SeededRNG(seed: seed) }

    /// How full the bar is. It drains during the rush.
    public var progress: Double { rushLeft > 0 ? rushLeft / Tuning.rushLength : min(1, Double(points) / Double(Tuning.goal)) }

    public mutating func step(_ dt: Double, shadow: [SIMD2<Double>]) -> [ZoomEvent] {
        var events: [ZoomEvent] = []
        rushLeft = max(0, rushLeft - dt)
        sinceLeap += dt
        if sinceLeap > Tuning.easeAfter { pace = max(Tuning.slowest, pace - Tuning.ease * dt) }

        for i in cars.indices {
            var c = cars[i]
            c.x += c.speed * dt
            if c.hop > 0 || c.hopSpeed > 0 {
                c.hop = max(0, c.hop + c.hopSpeed * dt)
                c.hopSpeed = c.hop > 0 ? c.hopSpeed - Tuning.gravity * dt : 0
            }
            let at = c.centre, half = SIMD2(c.kind.width, c.height) / 2 + SIMD2(repeating: Tuning.forgiveness)
            let touched = c.x > 0 && c.x < Wall.aspect && shadow.contains { abs($0.x - at.x) < half.x && abs($0.y - at.y) < half.y }
            // Once per meeting: it must leave his shadow before it can leap again.
            if touched, !c.touching, c.hop == 0 {
                c.hopSpeed = Tuning.leap
                if !c.boosted { c.speed *= Tuning.boost; c.boosted = true }
                leaps += 1; sinceLeap = 0
                if !calm { pace = min(Tuning.fastest, pace + Tuning.faster) }
                if rushLeft == 0 { points += 1 }
                events.append(.leapt(c.kind))
            }
            c.touching = touched
            cars[i] = c
        }
        cars.removeAll { $0.speed < 0 ? $0.x < -Tuning.edge : $0.x > Wall.aspect + Tuning.edge }

        if points >= Tuning.goal {
            points = 0
            if !calm { rushLeft = Tuning.rushLength; untilCar = 0; events.append(.rush) }
        }
        untilCar -= dt
        if untilCar <= 0, cars.count < (rushLeft > 0 ? Tuning.mostInRush : calm ? 3 : Tuning.most) {
            addCar()
            events.append(.whizzed)
            untilCar = rushLeft > 0 ? Tuning.rushEvery : calm ? 1.7 : Tuning.every
        }
        return events
    }

    private mutating func addCar() {
        // Racers come twice as often as the rest.
        if bag.isEmpty { bag = (VehicleKind.allCases + VehicleKind.allCases.filter(\.isRacer)).shuffled(using: &rng) }
        let kind = bag.removeLast()
        // The road that has waited longest, or any of the three the first time.
        let waited = lastUsed.min()!
        let road = lastUsed.indices.filter { lastUsed[$0] == waited }.randomElement(using: &rng)!
        // An empty road may change direction; a busy one never does, so cars don't drive into each other.
        if !cars.contains(where: { $0.road == road }) { goesLeft[road] = Bool.random(using: &rng) }
        nextID += 1
        lastUsed[road] = nextID
        let speed = pace * Double.random(in: 0.9...1.15, using: &rng) * (kind.isRacer ? 1.1 : 0.9) * (calm ? 0.6 : 1)
        cars.append(Car(id: nextID, kind: kind, road: road, x: goesLeft[road] ? Wall.aspect + Tuning.edge : -Tuning.edge,
                        speed: goesLeft[road] ? -speed : speed))
    }
}
