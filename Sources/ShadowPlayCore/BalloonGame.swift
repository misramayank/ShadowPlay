import Foundation
import GameCore
import simd

public struct Floater: Codable, Sendable, Identifiable, Equatable {
    public enum Kind: String, Codable, Sendable { case balloon, fast, giant, bubble }
    public var id: Int
    public var kind: Kind
    public var position, velocity: SIMD2<Double>
    public var radius, rise, phase: Double
    public var colour: Int
    public var hitsLeft = 1
    /// Seconds until a giant can be hit again.
    var rest = 0.0
}

/// Falls out of a popped balloon and bounces off his shadow.
public struct Toy: Codable, Sendable, Identifiable, Equatable {
    public var id: Int
    public var position, velocity: SIMD2<Double>
    public var angle, spin, age: Double
    public var look: Int
}

public enum VehicleKind: String, Codable, Sendable, CaseIterable {
    case fireTruck, dumpTruck, sportsCar, formula, raceCar, police, monster, bus
    case mixer, ambulance, garbage, tow, convertible, digger

    public var isRacer: Bool { [.sportsCar, .formula, .raceCar, .convertible].contains(self) }
    public var hasSiren: Bool { [.fireTruck, .police, .ambulance].contains(self) }
    /// The bigger it is, the more touches it takes.
    var hits: Int { isRacer ? 2 : [.police, .ambulance, .tow, .digger].contains(self) ? 3 : 4 }
    var speed: ClosedRange<Double> { isRacer ? 0.32...0.45 : [.police, .ambulance].contains(self) ? 0.24...0.3 : 0.14...0.2 }
    public var width: Double { isRacer ? 0.27 : self == .fireTruck || self == .bus ? 0.35 : 0.31 }
}

/// Drives along the road, either way. He can pop it too.
public struct Vehicle: Codable, Sendable, Identifiable, Equatable {
    public static let road = 0.97
    public var id: Int
    public var kind: VehicleKind
    public var x: Double
    /// Negative when driving right to left.
    public var speed: Double
    /// Height above the road while hopping.
    public var hop = 0.0
    var hopSpeed = 0.0
    public var hitsLeft: Int
    /// Seconds until it can be touched again. Counts down from 0.6.
    public var rest = 0.0
    /// How long his shadow has been on it without a break.
    var held = 0.0
    var height: Double { kind.width * (kind.isRacer ? 0.42 : 0.6) }
    /// Middle of the vehicle. Its wheels are on the road.
    public var centre: SIMD2<Double> { [x, Self.road - height / 2 - hop] }
}

public enum GameEvent: Sendable, Equatable {
    case popped(Floater), hit(Floater), bounced, party
    case vehicleComing(VehicleKind), vehicleHit(VehicleKind), vehiclePopped(VehicleKind, Floater)
}

/// Things float up, his shadow pops them, toys tumble out. There is no way to lose.
/// Lengths are in picture heights and times in seconds.
public struct BalloonGame: Codable, Sendable {
    public enum Tuning {
        public static let maxFloaters = 7, maxInParty = 18
        public static let spawnEvery = 0.9
        /// Extra reach around a balloon, so near misses count.
        public static let forgiveness = 0.04
        public static let colours = 5, toyLooks = 8
        public static let toyRadius = 0.045
        public static let toyLife = 9.0, maxToys = 22
        public static let gravity = 0.55
        /// Points to fill the bar. A bubble is 1, a balloon 2, a giant 4.
        public static let goal = 30
        public static let partyLength = 6.0
        /// Vehicles are the favourite, so the road stays busy.
        public static let vehicleEvery = 2.2, maxVehicles = 4
        public static let holdToHit = 1.4
    }

    public private(set) var floaters: [Floater] = []
    public private(set) var toys: [Toy] = []
    public private(set) var popped = 0
    public private(set) var points = 0
    public private(set) var parties = 0
    public private(set) var vehicles: [Vehicle] = []
    var untilVehicle = 2.0
    /// Every kind comes once before any repeats. The fire truck is first.
    var bag: [VehicleKind] = [.dumpTruck, .raceCar, .sportsCar, .fireTruck]
    public private(set) var partyLeft = 0.0
    public private(set) var time = 0.0
    /// Calm: slower, fewer, no parties, giants or fast ones.
    public var calm = false
    var rng: SeededRNG
    var untilSpawn = 0.0
    var nextID = 0
    var sinceGiant = 0

    public init(seed: UInt64) { rng = SeededRNG(seed: seed) }

    /// Pieces of the jigsaw shown during this party, 1...4. Each party adds one.
    public var puzzlePieces: Int { parties == 0 ? 0 : (parties - 1) % 4 + 1 }

    /// How full the bar is. It drains during the party.
    public var progress: Double {
        partyLeft > 0 ? partyLeft / Tuning.partyLength : min(1, Double(points) / Double(Tuning.goal))
    }

    /// `touches` are wall points that pop things. `shadow` is what toys bounce off, and new balloons keep clear of it.
    public mutating func step(_ dt: Double, touches: [SIMD2<Double>], shadow: [SIMD2<Double>] = []) -> [GameEvent] {
        time += dt
        partyLeft = max(0, partyLeft - dt)
        var events: [GameEvent] = []
        moveFloaters(dt)
        popTouched(touches, &events)
        moveToys(dt, shadow, &events)
        moveVehicles(dt, touches, &events)

        if points >= Tuning.goal, partyLeft == 0 {
            points = 0
            if !calm { partyLeft = Tuning.partyLength; parties += 1; untilSpawn = 0 }
            events.append(.party)
            // A finished jigsaw brings the fire truck.
            if puzzlePieces == 4 { bag.append(.fireTruck); untilVehicle = 0 }
        }
        untilSpawn -= dt
        let limit = partyLeft > 0 ? Tuning.maxInParty : calm ? 4 : Tuning.maxFloaters
        if untilSpawn <= 0, floaters.count < limit {
            spawn(awayFrom: shadow)
            untilSpawn = partyLeft > 0 ? 0.16 : calm ? 1.6 : Tuning.spawnEvery
        }
        return events
    }

    private mutating func moveFloaters(_ dt: Double) {
        for i in floaters.indices {
            let f = floaters[i]
            let sway = (f.kind == .bubble ? 0.07 : 0.035) * cos(time * (f.kind == .bubble ? 1.7 : 0.9) + f.phase)
            // Pushes fade, and it settles back to floating up.
            floaters[i].velocity += (SIMD2(sway, -f.rise) - f.velocity) * (1 - exp(-dt * 1.8))
            floaters[i].position += floaters[i].velocity * dt
            floaters[i].position.x = min(max(floaters[i].position.x, f.radius), Wall.aspect - f.radius)
            floaters[i].rest = max(0, f.rest - dt)
        }
        // Balloons nudge each other apart.
        for i in floaters.indices {
            for j in floaters.indices where j > i {
                let gap = floaters[j].position - floaters[i].position
                let far = simd_length(gap), overlap = floaters[i].radius + floaters[j].radius - far
                guard overlap > 0, far > 0.001 else { continue }
                let push = gap / far * overlap * min(1, dt * 12)
                floaters[i].velocity -= push; floaters[j].velocity += push
            }
        }
        floaters.removeAll { $0.position.y < -$0.radius * 2.5 }
    }

    private mutating func popTouched(_ touches: [SIMD2<Double>], _ events: inout [GameEvent]) {
        var gone: [Floater] = []
        for i in floaters.indices {
            let f = floaters[i]
            // Wait until it is properly in view, so it never pops unseen.
            guard f.position.y < 1, f.rest == 0,
                  let touch = touches.min(by: { simd_distance($0, f.position) < simd_distance($1, f.position) }),
                  simd_distance(touch, f.position) < f.radius + Tuning.forgiveness else { continue }
            floaters[i].hitsLeft -= 1
            if floaters[i].hitsLeft <= 0 { gone.append(floaters[i]); continue }
            // A giant bounces away and shrinks until the last hit.
            let away = f.position - touch
            floaters[i].velocity = (simd_length(away) > 0.01 ? simd_normalize(away) : SIMD2(0, -1)) * 0.45
            floaters[i].radius *= 0.88
            floaters[i].rest = 0.45
            events.append(.hit(floaters[i]))
        }
        for f in gone {
            floaters.removeAll { $0.id == f.id }
            popped += 1
            if partyLeft == 0 { points += f.kind == .giant ? 4 : f.kind == .bubble ? 1 : 2 }
            events.append(.popped(f))
            // The puff of air blows neighbours away.
            for i in floaters.indices {
                let gap = floaters[i].position - f.position, far = simd_length(gap)
                if far < f.radius + 0.3, far > 0.001 { floaters[i].velocity += gap / far * (f.radius + 0.3 - far) * 0.9 }
            }
            let count = f.kind == .giant ? 5 : f.kind == .bubble ? 0 : partyLeft > 0 ? 0 : 1
            for _ in 0..<count { dropToy(from: f) }
        }
    }

    private mutating func moveVehicles(_ dt: Double, _ touches: [SIMD2<Double>], _ events: inout [GameEvent]) {
        untilVehicle -= dt
        if untilVehicle <= 0, vehicles.count < (calm ? 2 : Tuning.maxVehicles) {
            if bag.isEmpty { bag = VehicleKind.allCases.shuffled(using: &rng) }
            let kind = bag.removeLast()
            let left = Double.random(in: 0..<1, using: &rng) < 0.4
            let speed = Double.random(in: kind.speed, using: &rng) * (calm ? 0.6 : 1)
            vehicles.append(Vehicle(id: nextID, kind: kind, x: left ? Wall.aspect + 0.25 : -0.25, speed: left ? -speed : speed, hitsLeft: kind.hits))
            nextID += 1
            events.append(.vehicleComing(kind))
            untilVehicle = Tuning.vehicleEvery * (calm ? 2 : 1)
        }
        var gone: Set<Int> = []
        for i in vehicles.indices {
            var v = vehicles[i]
            v.x += v.speed * dt
            v.rest = max(0, v.rest - dt)
            v.hopSpeed -= 1.6 * dt
            v.hop = max(0, v.hop + v.hopSpeed * dt)
            if v.hop == 0 { v.hopSpeed = 0 }

            let c = v.centre, half = SIMD2(v.kind.width, v.height) / 2 + SIMD2(repeating: 0.02)
            let touched = v.x > 0.1 && v.x < Wall.aspect - 0.1
                && touches.contains { abs($0.x - c.x) < half.x && abs($0.y - c.y) < half.y }
            // He has to let go and touch again. Staying on it works too, but slowly.
            let isNew = v.held == 0 || v.held > Tuning.holdToHit
            v.held = touched ? v.held + dt : 0
            if touched, isNew, v.rest == 0 {
                v.held = dt
                v.hitsLeft -= 1
                // It dashes off, so he has to chase it.
                v.speed *= 1.2
                v.rest = 0.6
                v.hopSpeed = 0.5
                let burst = Floater(id: nextID, kind: .giant, position: c, velocity: .zero, radius: 0.15, rise: 0, phase: 0,
                                    colour: Int.random(in: 0..<Tuning.colours, using: &rng))
                nextID += 1
                for _ in 0..<(v.hitsLeft > 0 ? 1 : v.kind.isRacer ? 3 : 5) { dropToy(from: burst) }
                if v.hitsLeft == 0 {
                    popped += 1
                    if partyLeft == 0 { points += v.kind.hits + 1 }
                    events.append(.vehiclePopped(v.kind, burst))
                    gone.insert(v.id)
                } else {
                    events.append(.vehicleHit(v.kind))
                }
            }
            if v.x < -0.3 || v.x > Wall.aspect + 0.3 { gone.insert(v.id) }
            vehicles[i] = v
        }
        vehicles.removeAll { gone.contains($0.id) }
        // Never leave the road empty for long.
        if !calm, vehicles.isEmpty { untilVehicle = min(untilVehicle, 0.7) }
    }

    private mutating func dropToy(from f: Floater) {
        if toys.count >= Tuning.maxToys { toys.removeFirst() }
        toys.append(Toy(id: nextID, position: f.position,
                        velocity: [.random(in: -0.35...0.35, using: &rng), .random(in: -0.45 ... -0.2, using: &rng)],
                        angle: 0, spin: .random(in: -3...3, using: &rng), age: 0,
                        look: Int.random(in: 0..<Tuning.toyLooks, using: &rng)))
        nextID += 1
    }

    private mutating func moveToys(_ dt: Double, _ shadow: [SIMD2<Double>], _ events: inout [GameEvent]) {
        let r = Tuning.toyRadius
        for i in toys.indices {
            var t = toys[i]
            t.age += dt
            t.velocity.y += Tuning.gravity * dt
            t.position += t.velocity * dt
            t.angle += t.spin * dt

            // Bounce away from the middle of whatever part of the shadow it is touching.
            let near = shadow.filter { simd_distance($0, t.position) < r + 0.035 }
            if !near.isEmpty {
                let middle = near.reduce(.zero, +) / Double(near.count)
                var out = t.position - middle
                // Buried in the shadow: go up.
                out = simd_length(out) > 0.004 ? simd_normalize(out) : SIMD2(0, -1)
                let into = simd_dot(t.velocity, out)
                if into < 0.25 {
                    if into < -0.15 { events.append(.bounced) }
                    t.velocity += out * (max(0.3, -into * 0.75) - into)
                    t.spin = t.velocity.x * 8
                }
            }
            if t.position.y > 1 - r, t.velocity.y > 0 {
                t.position.y = 1 - r
                t.velocity = [t.velocity.x * 0.8, t.velocity.y > 0.12 ? -t.velocity.y * 0.6 : 0]
                t.spin = 0
            }
            // On the ground, vehicles settle onto their wheels.
            if t.position.y > 1 - r * 1.3 { t.angle -= remainder(t.angle, 2 * .pi) * (1 - exp(-dt * 9)) }
            if t.position.x < r || t.position.x > Wall.aspect - r {
                t.position.x = min(max(t.position.x, r), Wall.aspect - r)
                t.velocity.x *= -0.7
            }
            let speed = simd_length(t.velocity)
            if speed > 1.2 { t.velocity *= 1.2 / speed }
            toys[i] = t
        }
        toys.removeAll { $0.age > Tuning.toyLife }
    }

    private mutating func spawn(awayFrom shadow: [SIMD2<Double>]) {
        let roll = Double.random(in: 0..<1, using: &rng)
        sinceGiant += 1
        var kind = Floater.Kind.balloon
        if roll < 0.4 { kind = .bubble } else if roll < 0.6, !calm { kind = .fast }
        if partyLeft > 0 { kind = roll < 0.5 ? .bubble : .fast }
        if !calm, partyLeft == 0, sinceGiant >= 14 { kind = .giant; sinceGiant = 0 }

        let size: ClosedRange<Double>, rise: ClosedRange<Double>
        switch kind {
        case .balloon: size = 0.07...0.095; rise = 0.08...0.13
        case .fast: size = 0.05...0.065; rise = 0.2...0.3
        case .giant: size = 0.17...0.18; rise = 0.07...0.08
        case .bubble: size = 0.025...0.055; rise = 0.1...0.18
        }
        let r = Double.random(in: size, using: &rng)
        let edge = r + 0.05
        // Of a few random spots, take the one farthest from other balloons and his shadow.
        let spots = (0..<8).map { _ in Double.random(in: edge...(Wall.aspect - edge), using: &rng) }
        let x = spots.max { gap($0, shadow) < gap($1, shadow) }!
        let up = Double.random(in: rise, using: &rng) * (calm ? 0.7 : 1)
        floaters.append(Floater(id: nextID, kind: kind, position: [x, 1 + r * 1.2], velocity: [0, -up], radius: r, rise: up,
                                phase: .random(in: 0...(2 * .pi), using: &rng),
                                colour: Int.random(in: 0..<Tuning.colours, using: &rng),
                                hitsLeft: kind == .giant ? 3 : 1))
        nextID += 1
    }

    private func gap(_ x: Double, _ shadow: [SIMD2<Double>]) -> Double {
        (floaters.filter { $0.position.y > 0.6 }.map { abs($0.position.x - x) } + shadow.map { abs($0.x - x) }).min() ?? 0
    }
}
