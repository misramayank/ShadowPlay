import Foundation
import GameCore
import simd

public enum SmashEvent: Sendable, Equatable { case cracked(SmashGame.Kind), broke(SmashGame.Kind), party }

/// A toy hammer grows out of his hand's shadow. What it touches cracks, then breaks, and a toy car comes out.
/// Lengths are in picture heights and times in seconds.
public struct SmashGame: Sendable {
    public enum Kind: Sendable, CaseIterable { case window, ice, crate, bricks, pot }

    public enum Tuning {
        /// Hand to hammer head, so the head lands on the wall and not on his hand.
        public static let handle = 0.25
        /// Extra reach of the head around a thing.
        static let reach = 0.09
        public static let hits = 3
        /// One strike, when in it the blow lands, and the time between strikes.
        public static let strike = 0.36, blow = 0.13
        static let between = 0.6, calmBetween = 1.1
        public static let places = [0.32, 0.89, 1.46], height = 0.66
        public static let half = SIMD2(0.19, 0.20)
        static let refill = 2.4
        public static let pieces = 3.2
        public static let goal = 8, partyLength = 6.0, toys = 8
    }

    public struct Thing: Sendable, Identifiable {
        public var id: Int
        public var place: Int
        public var kind: Kind
        /// The toy inside.
        public var toy: Int
        /// Where each blow landed, from the middle.
        public internal(set) var blows: [SIMD2<Double>] = []
        public internal(set) var age = 0.0
        public internal(set) var sinceBlow = 10.0
        public var centre: SIMD2<Double> { [Tuning.places[place], Tuning.height] }
    }

    /// A broken thing: its pieces fly about and the toy drives off.
    public struct Broken: Sendable, Identifiable {
        public var id: Int
        public var place: Int
        public var kind: Kind
        public var toy: Int
        public internal(set) var age = 0.0
        public var centre: SIMD2<Double> { [Tuning.places[place], Tuning.height] }
    }

    public private(set) var things: [Thing] = []
    public private(set) var broken: [Broken] = []
    public private(set) var smashed = 0
    /// The hand holding the hammer. Nil when he is not there.
    public private(set) var hand: SIMD2<Double>?
    public private(set) var partyLeft = 0.0
    public var calm = false
    private var lean = 0.0
    private var unseen = 0.0
    private var strikeAge: Double?
    private var strikeWay = 1.0
    private var target: Int?
    private var wait = 0.0
    private var refills = [0.0, 0.0, 0.0]
    private var points = 0
    private var nextID = 0
    private var rng: SeededRNG

    public init(seed: UInt64) {
        rng = SeededRNG(seed: seed)
        for place in Tuning.places.indices { add(at: place) }
    }

    public var progress: Double { partyLeft > 0 ? partyLeft / Tuning.partyLength : min(1, Double(points) / Double(Tuning.goal)) }

    /// How far the hammer leans from upright, including the strike.
    public var angle: Double {
        var a = 0.35 * lean
        if let t = strikeAge {
            // A short pull back, then down, then up again.
            let hit = t < Tuning.blow ? t / Tuning.blow : 1 - (t - Tuning.blow) / (Tuning.strike - Tuning.blow)
            a += strikeWay * (0.75 * hit * hit - 0.25 * sin(.pi * min(1, t / Tuning.blow)) * (1 - hit))
        }
        return a
    }

    private mutating func add(at place: Int) {
        // Never two the same, and never the same thing again in its place.
        let last = broken.last { $0.place == place }?.kind
        let free = Kind.allCases.filter { k in k != last && !things.contains { $0.kind == k } }
        nextID += 1
        things.append(Thing(id: nextID, place: place, kind: free.randomElement(using: &rng)!, toy: Int.random(in: 0..<Tuning.toys, using: &rng)))
    }

    /// `lean` is which side of his body the hand is on, -1...1.
    public mutating func step(_ dt: Double, hand seen: SIMD2<Double>?, lean side: Double = 0) -> [SmashEvent] {
        var events: [SmashEvent] = []
        partyLeft = max(0, partyLeft - dt)
        for i in things.indices { things[i].age += dt; things[i].sinceBlow += dt }
        for i in broken.indices { broken[i].age += dt }
        for place in refills.indices where refills[place] > 0 {
            refills[place] -= dt
            if refills[place] <= 0 { add(at: place) }
        }
        broken.removeAll { $0.age > Tuning.pieces }

        if let seen {
            unseen = 0
            hand = hand.map { $0 + (seen - $0) * (1 - exp(-dt / 0.07)) } ?? seen
            lean += (min(1, max(-1, side)) - lean) * (1 - exp(-dt * 5))
        } else {
            unseen += dt
            // Tracking loses hands for a moment now and then.
            if unseen > 0.8 { hand = nil; strikeAge = nil; target = nil }
        }
        wait = max(0, wait - dt)
        guard let hand else { return events }

        if let t = strikeAge {
            strikeAge = t + dt < Tuning.strike ? t + dt : nil
            if t < Tuning.blow, t + dt >= Tuning.blow, let i = things.firstIndex(where: { $0.id == target }) { strike(i, hand, &events) }
        } else if wait == 0 {
            let head = hand + SIMD2(sin(0.35 * lean), -cos(0.35 * lean)) * Tuning.handle
            // The head counts, and so does his hand, so reaching straight at something works too.
            let near = things.filter { $0.age > 0.5 }.map { ($0, min(Self.gap(head, $0), Self.gap(hand, $0) + 0.04)) }.min { $0.1 < $1.1 }
            if let near, near.1 < Tuning.reach {
                strikeAge = 0; target = near.0.id
                strikeWay = near.0.centre.x >= head.x ? 1 : -1
                wait = calm ? Tuning.calmBetween : Tuning.between
            }
        }
        return events
    }

    private static func gap(_ p: SIMD2<Double>, _ t: Thing) -> Double {
        simd_length(simd_max(abs(p - t.centre) - Tuning.half, .zero))
    }

    private mutating func strike(_ i: Int, _ hand: SIMD2<Double>, _ events: inout [SmashEvent]) {
        let head = hand + SIMD2(sin(angle), -cos(angle)) * Tuning.handle
        let spread = SIMD2(Double.random(in: -0.04...0.04, using: &rng), Double.random(in: -0.04...0.04, using: &rng))
        things[i].blows.append(simd_clamp(head - things[i].centre + spread, Tuning.half * -0.6, Tuning.half * 0.6))
        things[i].sinceBlow = 0
        let t = things[i]
        guard t.blows.count >= Tuning.hits else { events.append(.cracked(t.kind)); return }
        things.remove(at: i)
        broken.append(Broken(id: t.id, place: t.place, kind: t.kind, toy: t.toy))
        refills[t.place] = Tuning.refill
        smashed += 1
        events.append(.broke(t.kind))
        guard partyLeft == 0 else { return }
        points += 1
        if points >= Tuning.goal {
            points = 0
            if !calm { partyLeft = Tuning.partyLength; events.append(.party) }
        }
    }
}
