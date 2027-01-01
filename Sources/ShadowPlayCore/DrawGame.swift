import Foundation
import simd

public enum DrawEvent: Sendable, Equatable { case picked(Int), wiped }

/// Painting on the wall. Any part of his shadow on a pot picks its colour; anywhere else his hand paints.
public struct DrawGame: Sendable {
    public enum Tuning {
        public static let colours = 6
        /// The pot after the plain colours paints all of them side by side.
        public static let rainbow = 6
        public static let band = 0.022
        public static let potRadius = 0.056
        /// How far the pots' strip reaches towards the middle. Nothing is painted in it.
        public static let potReach = 0.095
        /// How long a touch takes to pick, for a tracked hand and for any other shadow.
        public static let handDwell = 0.15
        public static let shadowDwell = 0.5
        /// A touch is over, and the pot can be picked again, after this long uncovered.
        static let release = 0.7
        /// Long enough that brushing past doesn't wipe his picture.
        public static let wipeHold = 2.0
        static let shadowPoints = 2
        public static let line = 0.036
        /// Keep the line going when tracking loses the hand briefly.
        public static let patience = 0.8
        /// A bigger jump is a different hand or a mistake, so start a new line.
        public static let jump = 0.25
        static let spacing = 0.01
        static let strokePoints = 150
        /// The oldest paint goes first.
        static let maxPoints = 5000
    }

    public struct Stroke: Sendable, Equatable {
        public var colour: Int
        public var points: [SIMD2<Double>]
        /// Rainbow strokes only: one line for each colour, red first.
        public internal(set) var bands: [[SIMD2<Double>]] = []
        /// Which side red is on. Set once the line has a direction, then kept, so the colours never swap over.
        var side: Double?

        init(colour: Int, points: [SIMD2<Double>], side: Double? = nil) {
            self.colour = colour; self.points = points; self.side = side
        }

        mutating func findSide() {
            guard side == nil, let a = points.first, let b = points.last, simd_distance(a, b) > 0.05 else { return }
            side = b.x >= a.x ? 1 : -1
        }

        func withBands() -> Stroke {
            guard colour == Tuning.rainbow else { return self }
            var s = self
            let normals = points.indices.map { i in
                // Look a few points each way, so a shaky hand still gives smooth colours.
                let d = points[min(points.count - 1, i + 4)] - points[max(0, i - 4)], l = simd_length(d)
                return l > 0.0001 ? SIMD2(d.y, -d.x) / l * (side ?? 1) : SIMD2(0, -1)
            }
            s.bands = (0..<Tuning.colours).map { c in
                let away = (Double(Tuning.colours - 1) / 2 - Double(c)) * Tuning.band
                return points.indices.map { points[$0] + normals[$0] * away }
            }
            return s
        }
    }
    private struct Pen { var stroke: Stroke; var lost = 0.0 }

    private static let heights = [0.48, 0.62, 0.76, 0.90]
    /// Low at both sides, so an arm reaching up from below doesn't cross them while painting.
    /// Left: red, orange, yellow, rainbow. Right: the wipe button, green, blue, purple.
    public static let pots: [SIMD2<Double>] = heights.prefix(3).map { SIMD2(0.20, $0) }
        + heights.suffix(3).map { SIMD2(Wall.aspect - 0.20, $0) } + [SIMD2(0.20, heights[3])]
    /// Hold a shadow here to wipe the wall.
    public static let wipe = SIMD2(Wall.aspect - 0.20, heights[0])
    /// 0...1 while the wipe button is held.
    public var wiping: Double { wipeTouch.used ? 0 : min(1, wipeTouch.time / Tuning.wipeHold) }
    private var wipeTouch = Touch()

    public private(set) var colour = 0
    private var done: [Stroke] = []
    private var pens: [String: Pen] = [:]
    private struct Touch { var time = 0.0, gap = 0.0, used = false }
    private var handTouches: [Int: Touch] = [:], shadowTouches: [Int: Touch] = [:]

    public init() {}

    /// Everything painted, oldest first.
    public var strokes: [Stroke] { done + pens.sorted { $0.key < $1.key }.map { $0.value.stroke.withBands() } }

    /// Wipes the wall and keeps the colour.
    public mutating func clear() { done = []; pens = [:] }

    /// Ends a hand's line at once.
    public mutating func lift(_ id: String) {
        if let pen = pens.removeValue(forKey: id) { done.append(pen.stroke.withBands()) }
    }

    private static func onWipe(_ p: SIMD2<Double>) -> Bool { simd_distance(p, wipe) < Tuning.potRadius + 0.01 }

    /// The pot meant by a point. Anywhere down a side, even past the picture's edge, means the nearest pot there.
    static func pot(at p: SIMD2<Double>) -> Int? {
        let edge = pots[0].x + Tuning.potReach
        guard !onWipe(p), (0.36...1.2).contains(p.y),
              (-0.4...edge).contains(p.x) || (Wall.aspect - edge...Wall.aspect + 0.4).contains(p.x) else { return nil }
        let side = pots.indices.filter { (pots[$0].x < Wall.aspect / 2) == (p.x < Wall.aspect / 2) }
        return side.min { abs(pots[$0].y - p.y) < abs(pots[$1].y - p.y) }
    }

    /// True once for each touch. Short gaps don't end one, and quick taps add up.
    private mutating func touch(_ i: Int, byHand: Bool, covered: Bool, _ dt: Double) -> Bool {
        var t = (byHand ? handTouches[i] : shadowTouches[i]) ?? Touch()
        t.gap = covered ? 0 : t.gap + dt
        if covered { t.time += dt }
        let picks = !t.used && t.time >= (byHand ? Tuning.handDwell : Tuning.shadowDwell)
        if picks { t.used = true }
        let keep = t.gap > Tuning.release ? nil : t
        if byHand { handTouches[i] = keep } else { shadowTouches[i] = keep }
        return picks
    }

    /// `shadow` is his whole shadow, head and all.
    public mutating func step(_ dt: Double, hands: [String: SIMD2<Double>], shadow: [SIMD2<Double>] = []) -> [DrawEvent] {
        var events: [DrawEvent] = []
        let onWipe = hands.values.contains(where: Self.onWipe) || shadow.count(where: Self.onWipe) >= Tuning.shadowPoints
        wipeTouch.gap = onWipe ? 0 : wipeTouch.gap + dt
        if onWipe { wipeTouch.time += dt }
        if wipeTouch.gap > Tuning.release { wipeTouch = Touch() }
        if !wipeTouch.used, wipeTouch.time >= Tuning.wipeHold {
            wipeTouch.used = true
            clear()
            events.append(.wiped)
        }
        // His hand and the rest of his shadow are timed apart, so a hand still counts on a pot his body already covers.
        var picks: [(pot: Int, weight: Int)] = []
        for i in Self.pots.indices {
            if touch(i, byHand: true, covered: hands.values.contains { Self.pot(at: $0) == i }, dt) { picks.append((i, .max)) }
            let points = shadow.count { Self.pot(at: $0) == i }
            if touch(i, byHand: false, covered: points >= Tuning.shadowPoints, dt) { picks.append((i, points)) }
        }
        if let pick = picks.max(by: { $0.weight < $1.weight })?.pot, pick != colour {
            colour = pick
            for id in pens.keys.sorted() { lift(id) }
            events.append(.picked(colour))
        }

        for id in pens.keys where hands[id] == nil { pens[id]!.lost += dt }
        for (id, p) in hands.sorted(by: { $0.key < $1.key }) {
            guard (0...Wall.aspect).contains(p.x), (0...1).contains(p.y), Self.pot(at: p) == nil, !Self.onWipe(p) else { lift(id); continue }
            if pens[id] == nil, let other = pens.first(where: { hands[$0.key] == nil && simd_distance($0.value.stroke.points.last!, p) < Tuning.jump })?.key {
                // Tracking sometimes swaps left and right: carry the same line on.
                pens[id] = pens.removeValue(forKey: other)
            }
            if let last = pens[id]?.stroke.points.last, simd_distance(last, p) > Tuning.jump { lift(id) }
            guard var pen = pens[id] else { pens[id] = Pen(stroke: Stroke(colour: colour, points: [p])); continue }
            pen.lost = 0
            if simd_distance(pen.stroke.points.last!, p) >= Tuning.spacing { pen.stroke.points.append(p) }
            pen.stroke.findSide()
            if pen.stroke.points.count >= Tuning.strokePoints {
                done.append(pen.stroke.withBands())
                // Overlap a little, so the join doesn't show.
                pen.stroke.points = Array(pen.stroke.points.suffix(8))
            }
            pens[id] = pen
        }
        for id in pens.keys.sorted() where pens[id]!.lost > Tuning.patience { lift(id) }

        var total = done.reduce(0) { $0 + $1.points.count }
        while total > Tuning.maxPoints { total -= done.removeFirst().points.count }
        return events
    }
}
