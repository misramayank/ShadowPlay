import Foundation
import GameCore
import simd

public enum SnowEvent: Sendable, Equatable { case swept, opened, revealed, snowed, dropped }

/// Snow covers a picture, and any part of his shadow sweeps it away. Swept snow never comes back until the picture is done.
public struct SnowGame: Sendable {
    public enum Tuning {
        public static let columns = 48, rows = 27
        public static let sweep = 0.05
        /// Only snow below this height has to go, because he can't reach the top.
        public static let reach = 0.5
        /// When this much of it is gone, the rest melts.
        public static let enough = 0.8
        /// Long enough to open the gifts too.
        public static let celebration = 13.0
        public static let giftTouch = 0.11
        /// A gift waits this long after it is uncovered, so he sees it before it opens.
        static let giftWait = 0.8
        public static let toys = 8
        public static let melt = 0.8, snowfall = 1.2
        /// Santa crosses once the snow has melted, and only sometimes drops a gift.
        public static let crossing = 9.0, santaHeight = 0.13
        static let dropChance = 1.0 / 3, fall = 0.55
        public static let pictures = 7
    }

    public private(set) var covered = [Bool](repeating: true, count: Tuning.columns * Tuning.rows)
    public private(set) var picture = 0
    public private(set) var finished = 0
    /// Seconds left of the finished picture.
    public private(set) var celebrating = 0.0

    public enum Thing: Sendable, CaseIterable {
        case tree, truck, snowman
        var width: Double { switch self { case .tree: 0.56; case .truck: 0.62; case .snowman: 0.26 } }
    }
    /// What stands where, from left to right. Changes every round.
    public private(set) var order: [Thing] = [.truck, .tree, .snowman]
    /// Which way the truck faces and drives off.
    public private(set) var facesLeft = false
    /// A wrapped present beside the tree, with a toy car inside.
    public struct Gift: Sendable {
        public var x: Double
        public var toy: Int
        /// Seconds since it was uncovered and since it was opened.
        public internal(set) var seen = 0.0
        public internal(set) var opened: Double?
        /// How far above the ground it still is, when Santa dropped it.
        public internal(set) var height = 0.0
        public static let size = SIMD2(0.17, 0.15), ground = 0.94
        public var centre: SIMD2<Double> { [x, Self.ground - Self.size.y / 2] }
        /// The car leaves across the wider side.
        public var drivesLeft: Bool { x > Wall.aspect / 2 }
        /// The bottom of the car: it hops out, lands beside the gift and drives off.
        public var car: SIMD2<Double>? {
            guard let t = opened else { return nil }
            let hop = min(1, t / 0.9), drive = max(0, t - 1.2)
            let away = 0.2 * hop + 0.1 * drive + 0.12 * drive * drive
            return [x + (drivesLeft ? -away : away), Self.ground + 0.03 - 0.34 * sin(.pi * hop) - 0.1 * (1 - hop)]
        }
    }
    public private(set) var gifts: [Gift] = []
    private var willDrop = false
    private var rng: SeededRNG

    public init(seed: UInt64) {
        rng = SeededRNG(seed: seed)
        mix()
    }

    /// The middle of a thing, with even gaps between them.
    public func x(of thing: Thing) -> Double {
        let gap = (Wall.aspect - Thing.allCases.reduce(0) { $0 + $1.width }) / Double(Thing.allCases.count + 1)
        let before = order.prefix { $0 != thing }
        return before.reduce(gap) { $0 + $1.width + gap } + thing.width / 2
    }

    /// The truck never stays in the same place twice running.
    private mutating func mix() {
        let old = order.firstIndex(of: .truck)
        repeat { order.shuffle(using: &rng) } while order.firstIndex(of: .truck) == old
        facesLeft = Bool.random(using: &rng)
        let toys = Array(0..<Tuning.toys).shuffled(using: &rng), tree = x(of: .tree)
        gifts = [Gift(x: tree - 0.19, toy: toys[0]), Gift(x: tree + 0.19, toy: toys[1])]
        willDrop = Double.random(in: 0..<1, using: &rng) < Tuning.dropChance
    }

    /// Santa's sleigh, only while the finished picture is showing. He starts from the truck's side,
    /// so a gift dropped there leaves time to open it.
    public var santa: (x: Double, goesLeft: Bool)? {
        let t = (Tuning.celebration - celebrating - Tuning.melt) / Tuning.crossing
        guard celebrating > 0, (0..<1).contains(t) else { return nil }
        let along = -0.35 + t * (Wall.aspect + 0.7)
        let left = order[1] == .truck ? facesLeft : order[2] == .truck
        return (left ? Wall.aspect - along : along, left)
    }

    /// The gift falls in front of the truck, the only place with room for it.
    private mutating func dropGift() -> [SnowEvent] {
        guard willDrop, let santa else { return [] }
        let spot = x(of: .truck), sack = santa.x + (santa.goesLeft ? 0.135 : -0.135)
        guard santa.goesLeft ? sack <= spot : sack >= spot else { return [] }
        willDrop = false
        let toy = (0..<Tuning.toys).first { t in !gifts.contains { $0.toy == t } } ?? 0
        gifts.append(Gift(x: spot, toy: toy, height: Gift.ground - Gift.size.y - Tuning.santaHeight))
        return [.dropped]
    }

    private func uncovered(_ p: SIMD2<Double>) -> Bool {
        if celebrating > 0 { return celebrating > Tuning.snowfall }
        let near = covered.indices.filter { simd_distance(Self.centre($0), p) < 0.07 }
        return near.count { !covered[$0] } * 10 >= near.count * 7
    }

    /// Any part of his shadow opens a gift he can see.
    private mutating func openGifts(_ dt: Double, _ shadow: [SIMD2<Double>]) -> [SnowEvent] {
        var events: [SnowEvent] = []
        for i in gifts.indices {
            if let t = gifts[i].opened { gifts[i].opened = t + dt; continue }
            if gifts[i].height > 0 { gifts[i].height = max(0, gifts[i].height - Tuning.fall * dt); continue }
            guard uncovered(gifts[i].centre) else { continue }
            gifts[i].seen += dt
            if gifts[i].seen > Tuning.giftWait, shadow.contains(where: { simd_distance($0, gifts[i].centre) < Tuning.giftTouch }) {
                gifts[i].opened = 0
                events.append(.opened)
            }
        }
        return events
    }

    /// 0...1 towards the rest melting.
    public var progress: Double {
        if celebrating > 0 { return 1 }
        let low = covered.indices.filter { Self.centre($0).y > Tuning.reach }
        return min(1, Double(low.count { !covered[$0] }) / Double(low.count) / Tuning.enough)
    }

    /// How solid the snow looks: it melts away at the end, then new snow fades in.
    public var snowOpacity: Double {
        guard celebrating > 0 else { return 1 }
        let gone = Tuning.celebration - celebrating
        return celebrating < Tuning.snowfall ? 1 - celebrating / Tuning.snowfall : max(0, 1 - gone / Tuning.melt)
    }

    static func centre(_ i: Int) -> SIMD2<Double> {
        [(Double(i % Tuning.columns) + 0.5) / Double(Tuning.columns) * Wall.aspect, (Double(i / Tuning.columns) + 0.5) / Double(Tuning.rows)]
    }

    public mutating func step(_ dt: Double, shadow: [SIMD2<Double>]) -> [SnowEvent] {
        let gifts = openGifts(dt, shadow)
        if celebrating > 0 {
            let before = celebrating
            celebrating = max(0, celebrating - dt)
            let dropped = dropGift()
            if before >= Tuning.snowfall, celebrating < Tuning.snowfall {
                covered = covered.map { _ in true }
                return gifts + [.snowed]
            }
            if celebrating == 0 { picture = (picture + 1) % Tuning.pictures; mix() }
            return gifts + dropped
        }
        let cell = SIMD2(Wall.aspect / Double(Tuning.columns), 1 / Double(Tuning.rows))
        var swept = 0
        for p in shadow where (0...Wall.aspect).contains(p.x) && (0...1).contains(p.y) {
            let x0 = max(0, Int((p.x - Tuning.sweep) / cell.x)), x1 = min(Tuning.columns - 1, Int((p.x + Tuning.sweep) / cell.x))
            let y0 = max(0, Int((p.y - Tuning.sweep) / cell.y)), y1 = min(Tuning.rows - 1, Int((p.y + Tuning.sweep) / cell.y))
            for y in y0...y1 {
                for x in x0...x1 {
                    let i = y * Tuning.columns + x
                    if covered[i], simd_distance(Self.centre(i), p) < Tuning.sweep { covered[i] = false; swept += 1 }
                }
            }
        }
        guard swept > 0 else { return gifts }
        if progress >= 1 {
            finished += 1
            celebrating = Tuning.celebration
            return gifts + [.swept, .revealed]
        }
        return gifts + [.swept]
    }
}
