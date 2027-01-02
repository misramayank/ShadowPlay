import Foundation
import GameCore
import simd

public enum RaceEvent: Sendable, Equatable { case crashed(RaceGame.Crash), returned, gate, burst(RaceGame.Prop.Kind), jumped, landed(RaceGame.Crash) }

/// A racing car seen from behind on a winding road. It drives while his shadow is there, and goes left and right with it.
/// Sideways lengths are in picture heights at the car, from the middle of the picture. Forward, 1 is the distance
/// from the eye to the car.
public struct RaceGame: Sendable {
    /// Ways to tumble. Each comes once before any repeats.
    public enum Crash: Sendable, CaseIterable { case flip, over, top, roll, splash }

    /// What the road goes through. Every gate leads into the next one.
    public enum Place: Int, Sendable, CaseIterable {
        case country, city, farm, site, beach
        /// What stands beside the road there.
        var props: [Prop.Kind] {
            switch self {
            case .country: [.hay, .tyres, .leaves]
            case .city: [.bin, .hydrant]
            case .farm: [.hay, .leaves]
            case .site: [.cones, .tyres]
            case .beach: [.castle, .bucket]
            }
        }
    }

    /// Something soft beside the road that bursts when the car meets it.
    public struct Prop: Sendable {
        public enum Kind: Sendable, CaseIterable { case hay, tyres, leaves, bin, hydrant, cones, castle, bucket }
        public var z: Double
        /// -1 on the left of the road, 1 on the right.
        public var side: Double
        public var kind: Kind
    }
    /// The bits of a prop flying about.
    public struct Burst: Sendable {
        public var x: Double
        public var kind: Prop.Kind
        public internal(set) var age = 0.0
    }

    public enum Tuning {
        /// The horizon, and where the car's wheels are: high enough to show above his shadow.
        public static let horizon = 0.28, wheels = 0.62
        public static let slowest = 1.5, fastest = 2.2
        /// Seconds on the road from slowest to fastest.
        static let speedUp = 60.0
        public static let roadHalf = 0.28, calmHalf = 0.38
        /// The middle of the car may be this far past the edge before it crashes.
        static let edge = 0.05
        /// Distance between bends, and how far the road goes sideways.
        static let bend = 7.0, widest = 0.45, sharpest = 0.65
        public static let view = 26.0
        public static let gateEvery = 45.0
        public static let tumble = 1.2, comeBack = 0.9
        /// After a crash the car keeps to the road this long, so he sees it is back before he can crash again.
        static let grace = 0.8
        static let follow = 0.22
        /// Props stand this far past the edge of the road, close enough to clip without leaving it.
        public static let propOut = 0.17
        static let propEvery = 0.75, propReach = 0.2
        public static let burst = 1.3
        /// A ramp on the middle of the road. The car takes off at its top end.
        public static let rampLong = 0.7, rampHigh = 0.10, rampHalf = 0.17
        static let rampReach = 0.25, firstRamp = 12.0, rampEvery = 17.0...24.0
        /// Seconds in the air, and how high it goes.
        public static let airTime = 1.1
        static let airHigh = 0.27
        /// Room for a whole jump and its crash before a gate.
        static let beforeGate = 5.0, afterGate = 2.0
        /// A crashing car slides on, away from the road, but never out of the picture.
        static let slide = 0.2, farthest = 0.74
        /// Tracking can lose him for a moment, so the car only brakes after this long without him.
        static let patience = 0.6
    }

    /// How far the car has gone.
    public private(set) var distance = 0.0
    public private(set) var x = 0.0
    public private(set) var speed = 0.0
    /// Which way it is steering, about -1...1, to lean the picture.
    public private(set) var steer = 0.0
    /// Seconds since a crash. Nil while driving.
    public private(set) var crash: Double?
    public private(set) var crashes = 0
    public private(set) var crashKind = Crash.flip
    /// Which side of the road it left by: -1 or 1.
    public private(set) var crashSide = 1.0
    public private(set) var props: [Prop] = []
    public private(set) var bursts: [Burst] = []
    /// Where the top end of each ramp is.
    public private(set) var ramps: [Double] = []
    public private(set) var jumps = 0
    /// Seconds in the air. Nil with the wheels on something.
    public private(set) var air: Double?
    /// How high the wheels are, on a ramp or in the air.
    public private(set) var lift = 0.0
    /// The ramp it is driving up.
    private var climbing: Double?
    /// It came down from a jump, so it tumbles along the road and not away from it.
    private var landed = false
    private var landBag: [Crash] = []
    private var nextRamp = Tuning.firstRamp
    private var crashBag: [Crash] = []
    private var nextProp = 5.0
    public private(set) var gates = 0
    public var calm = false
    private var crashX = 0.0
    /// Seconds of good driving. A crash after a jump doesn't count against it.
    private var onRoad = 0.0
    private var sinceBack = 0.0
    private var alone = Tuning.patience
    private var lastTarget: Double?
    /// 1 or -1, changing with every crash, so it never tumbles the same way twice running.
    public private(set) var crashTurn = 1.0
    /// Where the road is at each bend. The first ones are straight.
    private var bends = [0.0, 0.0]
    private let firstPlace: Int
    private var rng: SeededRNG

    public init(seed: UInt64) {
        rng = SeededRNG(seed: seed)
        firstPlace = Int(seed % UInt64(Place.allCases.count))
        addBends()
    }

    public var roadHalf: Double { calm ? Tuning.calmHalf : Tuning.roadHalf }

    /// The middle of the road at a distance from the start.
    public func road(at z: Double) -> Double {
        let t = max(0, z / Tuning.bend), i = min(Int(t), bends.count - 2), f = min(1, t - Double(i))
        return bends[i] + (bends[i + 1] - bends[i]) * f * f * (3 - 2 * f)
    }

    public func place(at z: Double) -> Place {
        Place.allCases[(firstPlace + Int(max(0, z) / Tuning.gateEvery)) % Place.allCases.count]
    }

    /// Where a point on the ground is in the picture. `ahead` is measured from the eye, so the car is at 1.
    public static func project(_ side: Double, ahead: Double) -> SIMD2<Double> {
        [Wall.aspect / 2 + side / ahead, Tuning.horizon + (Tuning.wheels - Tuning.horizon) / ahead]
    }

    private mutating func addBends() {
        while Double(bends.count - 2) * Tuning.bend < distance + Tuning.view + Tuning.bend {
            // Always a real turn, never too sharp to walk along with.
            let last = bends.last!
            var next = last
            while abs(next - last) < 0.25 || abs(next - last) > Tuning.sharpest {
                next = Double.random(in: -Tuning.widest...Tuning.widest, using: &rng)
            }
            bends.append(next)
        }
        while nextProp < distance + Tuning.view {
            // Gates keep their posts clear.
            let toGate = abs(remainder(nextProp, Tuning.gateEvery))
            if toGate > 0.8 {
                props.append(Prop(z: nextProp, side: Bool.random(using: &rng) ? 1 : -1, kind: place(at: nextProp).props.randomElement(using: &rng)!))
            }
            nextProp += Tuning.propEvery * Double.random(in: 0.7...1.3, using: &rng)
        }
        props.removeAll { $0.z < distance - 1 }
        while nextRamp < distance + Tuning.view {
            let past = nextRamp.truncatingRemainder(dividingBy: Tuning.gateEvery)
            if past < Tuning.afterGate { nextRamp += Tuning.afterGate - past }
            if past > Tuning.gateEvery - Tuning.beforeGate { nextRamp += Tuning.gateEvery - past + Tuning.afterGate }
            ramps.append(nextRamp)
            nextRamp += Double.random(in: Tuning.rampEvery, using: &rng)
        }
        ramps.removeAll { $0 < distance - 1 }
    }

    public func x(of prop: Prop) -> Double { road(at: prop.z) + prop.side * (roadHalf + Tuning.propOut) }

    private mutating func hitProps(from start: Double) -> [RaceEvent] {
        let hit = props.filter { $0.z > start - 0.1 && $0.z < distance + 0.1 && abs(x(of: $0) - x) < Tuning.propReach }
        guard !hit.isEmpty else { return [] }
        bursts += hit.map { Burst(x: x(of: $0), kind: $0.kind) }
        props.removeAll { p in hit.contains { $0.z == p.z } }
        return hit.map { .burst($0.kind) }
    }

    /// Up the ramp, through the air and down. Returns what happened on the way.
    private mutating func jump(_ dt: Double, from start: Double) -> [RaceEvent] {
        if let t = air {
            let now = t + dt, u = now / Tuning.airTime
            guard u >= 1 else {
                air = now
                lift = Tuning.rampHigh * (1 - u) + Tuning.airHigh * 4 * u * (1 - u)
                return []
            }
            air = nil; lift = 0
            jumps += 1
            // No pond on the road.
            if landBag.isEmpty { landBag = Crash.allCases.filter { $0 != .splash }.shuffled(using: &rng) }
            let kind = landBag.removeLast()
            startCrash(kind, landed: true)
            return [.landed(kind)]
        }
        if climbing == nil {
            climbing = ramps.first { top in
                let foot = top - Tuning.rampLong
                return foot > start && foot <= distance && abs(x - road(at: foot)) < Tuning.rampReach
            }
        }
        guard let top = climbing else { return [] }
        lift = Tuning.rampHigh * min(1, max(0, 1 - (top - distance) / Tuning.rampLong))
        guard distance >= top else { return [] }
        climbing = nil; air = 0
        return [.jumped]
    }

    private mutating func startCrash(_ kind: Crash, landed: Bool) {
        crash = 0; crashX = x; crashKind = kind
        crashTurn = -crashTurn
        self.landed = landed
    }

    /// `target` is where his shadow is, from 0 to the picture's width. Nil means he is not there, and the car stops.
    public mutating func step(_ dt: Double, target: Double?) -> [RaceEvent] {
        for i in bursts.indices { bursts[i].age += dt }
        bursts.removeAll { $0.age > Tuning.burst }
        let start = distance
        if let t = crash {
            let now = t + dt
            speed *= exp(-dt * 3)
            distance += speed * dt
            addBends()
            if now < Tuning.tumble {
                crash = now
                let t = now / Tuning.tumble
                let goal = landed ? road(at: distance) : min(max(crashX + crashSide * Tuning.slide, -Tuning.farthest), Tuning.farthest)
                x = crashX + (goal - crashX) * (1 - (1 - t) * (1 - t))
                return hitProps(from: start)
            }
            if t < Tuning.tumble { crashX = x }
            let back = min(1, (now - Tuning.tumble) / Tuning.comeBack)
            x = crashX + (road(at: distance) - crashX) * back * back * (3 - 2 * back)
            crash = back < 1 ? now : nil
            guard back == 1 else { return [] }
            if !landed { onRoad = 0 }
            sinceBack = 0; steer = 0; lastTarget = nil
            return [.returned]
        }

        alone = target == nil ? alone + dt : 0
        let stopping = alone >= Tuning.patience
        onRoad = stopping ? 0 : onRoad + dt
        sinceBack = stopping ? 0 : sinceBack + dt
        let top = stopping ? 0 : calm ? Tuning.slowest * 0.7
            : Tuning.slowest + (Tuning.fastest - Tuning.slowest) * min(1, onRoad / Tuning.speedUp)
        speed += (top - speed) * (1 - exp(-dt * (stopping ? 3 : 1.2)))
        if stopping, speed < 0.03 { speed = 0 }
        // A jump once begun is always finished.
        let jumping = climbing != nil || air != nil
        if jumping { speed = max(speed, calm ? Tuning.slowest * 0.7 : Tuning.slowest) }
        distance += speed * dt
        addBends()

        let middle = road(at: distance)
        var goal = middle
        if let target {
            goal = target - Wall.aspect / 2
            lastTarget = goal
        } else if let last = lastTarget {
            // He stepped out of the side of the picture: the car keeps going that way, off the road.
            // Anywhere else, it stays where it is on the road.
            goal = abs(last) > 0.5 ? (last > 0 ? 1 : -1) * Wall.aspect / 2 : x
        }
        if jumping || (crashes + jumps > 0 && sinceBack < Tuning.grace) { goal = min(max(goal, middle - roadHalf * 0.8), middle + roadHalf * 0.8) }
        let old = x
        x += (goal - x) * (1 - exp(-dt / Tuning.follow))
        if dt > 0 { steer += (min(1, max(-1, (x - old) / dt * 1.6)) - steer) * (1 - exp(-dt * 8)) }

        var events = speed > 0 && air == nil ? hitProps(from: start) : []
        events += jump(dt, from: start)
        // Counted from the start, so a gate passed while tumbling still chimes afterwards.
        if Int(distance / Tuning.gateEvery) > gates { gates += 1; events.append(.gate) }
        if speed > 0, crash == nil, air == nil, climbing == nil, abs(x - middle) > roadHalf + Tuning.edge {
            crashes += 1
            crashSide = x > middle ? 1 : -1
            if crashBag.isEmpty { crashBag = Crash.allCases.shuffled(using: &rng) }
            startCrash(crashBag.removeLast(), landed: false)
            events.append(.crashed(crashKind))
        }
        return events
    }
}
