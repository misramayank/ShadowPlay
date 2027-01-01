import Foundation
import GameCore
import simd

/// Learns how high his shadow's hands get, in wall units, so things stay reachable.
public struct Reach: Codable, Sendable {
    /// A starting guess, from the first tries.
    public static let usual = 0.58
    var heights: [Double] = []
    public init() {}

    public mutating func add(_ hand: SIMD2<Double>) {
        guard (0...1).contains(hand.y), (0...Wall.aspect).contains(hand.x) else { return }
        heights.append(hand.y)
        if heights.count > 900 { heights.removeFirst(300) }
    }

    /// A height he gets to regularly, not his single best stretch.
    public var top: Double {
        guard heights.count >= 150 else { return Self.usual }
        return min(max(heights.sorted()[heights.count / 10], 0.40), 0.62)
    }
}

public enum JigsawEvent: Sendable, Equatable { case started, grabbed, placed, finished }

/// One big piece at a time. A hand carries it; any other touch of his shadow nudges it home. It cannot go wrong.
public struct JigsawGame: Codable, Sendable {
    public enum Tuning {
        public static let bottom = 0.96
        public static let snap = 0.10
        /// Extra reach around a loose piece.
        public static let grab = 0.05
        /// Hold on this long when tracking loses the hand.
        public static let patience = 1.0
        public static let nudge = 0.16
        /// After a hand had the piece, any part of his shadow keeps it gliding home for this long.
        public static let memory = 4.0
        public static let glide = 0.25
        public static let celebration = 7.0
        public static let pictures = 5
        /// The tow truck comes first.
        public static let firstPicture = 4
        /// How many pieces a puzzle can have.
        public static let sizes = [4, 9]
        public static let usualSize = 9
        /// A carried piece sits this much of its height above the hand.
        static let lift = 0.3
    }

    public struct Board: Codable, Sendable, Equatable {
        public var origin, size: SIMD2<Double>
        public var columns: Int
        public var rows = 2
        public var piece: SIMD2<Double> { size / SIMD2(Double(columns), Double(rows)) }
        public var count: Int { columns * rows }
        public func home(_ i: Int) -> SIMD2<Double> {
            origin + piece * SIMD2(Double(i % columns) + 0.5, Double(i / columns) + 0.5)
        }
    }

    public private(set) var board: Board
    /// Pieces in each puzzle.
    public private(set) var pieces: Int
    public private(set) var picture = Tuning.firstPicture
    public private(set) var finished = 0
    public private(set) var placed: [Int] = []
    /// The piece waiting or being carried.
    public private(set) var loose: Int?
    public private(set) var position = SIMD2<Double>.zero
    public private(set) var holder: String?
    public private(set) var celebrating = 0.0
    public private(set) var time = 0.0
    var order: [Int] = []
    var lost = 0.0, waiting = 0.0
    /// Time since a hand last had this piece. Nil if none has.
    var sinceHeld: Double?
    var onLeft = true
    var rng: SeededRNG

    public init(seed: UInt64, pieces: Int = Tuning.usualSize, reachTop: Double = Reach.usual) {
        self.pieces = pieces
        rng = SeededRNG(seed: seed)
        board = Self.board(top: reachTop, pieces: pieces)
        deal()
    }

    /// Changes the number of pieces and starts the same picture again.
    public mutating func resize(to pieces: Int, reachTop: Double = Reach.usual) {
        self.pieces = pieces
        celebrating = 0
        board = Self.board(top: reachTop, pieces: pieces)
        deal()
    }

    /// As big as he can manage, in the middle, leaving room for a loose piece on both sides.
    /// The board goes above his reach, but a hand at `top` still gets a piece close enough to snap into the top row.
    static func board(top: Double, pieces: Int) -> Board {
        let columns = pieces == 4 ? 2 : 3, rows = pieces / columns
        let reachable = (Tuning.bottom + Tuning.snap - top) / (1 - (0.5 + Tuning.lift) / Double(rows))
        let fits = (Wall.aspect - 0.12) / (1 + 2 / Double(columns)) / 1.5
        let height = min(reachable, fits, 0.62)
        let size = SIMD2(height * 1.5, height)
        return Board(origin: [(Wall.aspect - size.x) / 2, Tuning.bottom - height], size: size, columns: columns, rows: rows)
    }

    private mutating func deal() {
        placed = []
        order = Array(0..<board.count).shuffled(using: &rng)
        nextPiece()
    }

    private mutating func nextPiece() {
        holder = nil; lost = 0; waiting = 0.5; sinceHeld = nil
        loose = order.popLast()
        let gap = board.piece.x / 2 + 0.06
        position = [onLeft ? board.origin.x - gap : board.origin.x + board.size.x + gap, board.origin.y + board.size.y * 0.5]
        onLeft.toggle()
    }

    /// `shadow` is his arms. `body` is his whole shadow, which only helps a piece a hand has just had.
    public mutating func step(_ dt: Double, hands: [String: SIMD2<Double>], shadow: [SIMD2<Double>] = [],
                              body: [SIMD2<Double>] = [],
                              reachTop: Double = Reach.usual) -> [JigsawEvent] {
        time += dt
        if celebrating > 0 {
            celebrating -= dt
            guard celebrating <= 0 else { return [] }
            celebrating = 0
            picture = (picture + 1) % Tuning.pictures
            board = Self.board(top: reachTop, pieces: pieces)
            deal()
            return [.started]
        }
        guard let piece = loose else { return [] }
        waiting = max(0, waiting - dt)
        guard waiting == 0 else { return [] }

        var events: [JigsawEvent] = []
        let half = board.piece / 2 + SIMD2(repeating: Tuning.grab)
        func touches(_ p: SIMD2<Double>) -> Bool { abs(p.x - position.x) < half.x && abs(p.y - position.y) < half.y }

        sinceHeld = sinceHeld.map { $0 + dt }
        if let id = holder {
            if let hand = hands[id] {
                lost = 0; sinceHeld = 0
                // A little above the hand, so its shadow doesn't hide the piece.
                position += (hand - SIMD2(0, board.piece.y * Tuning.lift) - position) * (1 - exp(-dt * 10))
            } else {
                lost += dt
                if lost > Tuning.patience { holder = nil }
            }
        }
        if holder == nil || lost > 0 {
            if let near = hands.filter({ touches($0.value) })
                .min(by: { ($0.value - position).lengthSquared < ($1.value - position).lengthSquared }) {
                if holder == nil { events.append(.grabbed) }
                holder = near.key; lost = 0; sinceHeld = 0
            } else if case let helped = (sinceHeld ?? .infinity) < Tuning.memory,
                      shadow.contains(where: touches) || (helped && body.contains(where: touches)) {
                let way = board.home(piece) - position
                position += way / max(0.001, simd_length(way)) * min(simd_length(way), (helped ? Tuning.glide : Tuning.nudge) * dt)
            }
        }
        position.x = min(max(position.x, board.piece.x / 2), Wall.aspect - board.piece.x / 2)
        position.y = min(max(position.y, board.piece.y / 2), 1 - board.piece.y / 2)

        if simd_distance(position, board.home(piece)) < Tuning.snap {
            placed.append(piece)
            events.append(.placed)
            if order.isEmpty {
                loose = nil; holder = nil
                finished += 1
                celebrating = Tuning.celebration
                events.append(.finished)
            } else {
                nextPiece()
            }
        }
        return events
    }
}

extension SIMD2<Double> {
    var lengthSquared: Double { simd_length_squared(self) }
}
