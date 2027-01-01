import Foundation
import simd

// Spaces used everywhere:
//   image: camera picture, 0...1 on both axes, y down
//   camera: metres from the phone's camera, x right, y down, z forward
//   wall: projected picture, x 0...Wall.aspect, y 0...1 down

public enum Wall {
    public static let aspect = 16.0 / 9.0
}

/// Pinhole camera, in image (0...1) units.
public struct Intrinsics: Sendable, Equatable {
    public var fx, fy, cx, cy: Double
    public init(fx: Double, fy: Double, cx: Double, cy: Double) {
        self.fx = fx; self.fy = fy; self.cx = cx; self.cy = cy
    }
    public func point(at image: SIMD2<Double>, depth: Double) -> SIMD3<Double> {
        [(image.x - cx) / fx * depth, (image.y - cy) / fy * depth, depth]
    }
    public func image(of p: SIMD3<Double>) -> SIMD2<Double> {
        [p.x / p.z * fx + cx, p.y / p.z * fy + cy]
    }
}

/// The wall as z = a·x + b·y + c in camera space.
public struct WallPlane: Sendable, Equatable {
    public var a, b, c: Double
    public init(a: Double, b: Double, c: Double) { self.a = a; self.b = b; self.c = c }

    /// Distance in front of the wall (towards the phone), in metres.
    public func distance(_ p: SIMD3<Double>) -> Double {
        (a * p.x + b * p.y + c - p.z) / (a * a + b * b + 1).squareRoot()
    }

    /// Least squares, refitted without outliers such as pillows against the wall.
    public static func fit(_ points: [SIMD3<Double>]) -> WallPlane? {
        guard points.count >= 50 else { return nil }
        var kept = points
        var plane: WallPlane?
        for _ in 0..<8 {
            guard let next = leastSquares(kept) else { return nil }
            plane = next
            let errors = kept.map { abs(next.distance($0)) }.sorted()
            let limit = max(0.015, errors[errors.count / 2] * 2.5)
            let trimmed = kept.filter { abs(next.distance($0)) <= limit }
            if trimmed.count == kept.count || trimmed.count < 50 { break }
            kept = trimmed
        }
        return plane
    }

    private static func leastSquares(_ points: [SIMD3<Double>]) -> WallPlane? {
        var m = [[Double]](repeating: [0, 0, 0, 0], count: 3)
        for p in points {
            let row = [p.x, p.y, 1]
            for i in 0..<3 {
                for j in 0..<3 { m[i][j] += row[i] * row[j] }
                m[i][3] += row[i] * p.z
            }
        }
        return solveLinear(m).map { WallPlane(a: $0[0], b: $0[1], c: $0[2]) }
    }
}

/// Maps image points on the wall to wall points.
public struct Homography: Sendable, Equatable {
    var h: [Double]

    public func apply(_ p: SIMD2<Double>) -> SIMD2<Double> {
        let w = h[6] * p.x + h[7] * p.y + 1
        return [(h[0] * p.x + h[1] * p.y + h[2]) / w, (h[3] * p.x + h[4] * p.y + h[5]) / w]
    }

    /// Needs four or more pairs.
    public static func fit(from: [SIMD2<Double>], to: [SIMD2<Double>]) -> Homography? {
        guard from.count == to.count, from.count >= 4 else { return nil }
        var m = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
        for (p, q) in zip(from, to) {
            let rows = [
                ([p.x, p.y, 1, 0, 0, 0, -q.x * p.x, -q.x * p.y], q.x),
                ([0, 0, 0, p.x, p.y, 1, -q.y * p.x, -q.y * p.y], q.y)
            ]
            for (row, value) in rows {
                for i in 0..<8 {
                    for j in 0..<8 { m[i][j] += row[i] * row[j] }
                    m[i][8] += row[i] * value
                }
            }
        }
        return solveLinear(m).map(Homography.init(h:))
    }

    public func worstError(from: [SIMD2<Double>], to: [SIMD2<Double>]) -> Double {
        zip(from, to).map { simd_distance(apply($0), $1) }.max() ?? .infinity
    }

    /// Fits the largest group of pairs that agree, so a reflection mistaken for a dot is ignored.
    /// Leaving any out takes seven that agree: when a projector lags, each dot is seen where the one
    /// before it was, and six of a 3 × 3 grid then agree on a wrong answer.
    public static func fitIgnoringStrays(from: [SIMD2<Double>], to: [SIMD2<Double>],
                                         within limit: Double) -> (fit: Homography, used: [Int])? {
        guard from.count == to.count, from.count >= 6 else { return nil }
        func fit(_ used: [Int]) -> Homography? {
            guard let f = Homography.fit(from: used.map { from[$0] }, to: used.map { to[$0] }),
                  f.worstError(from: used.map { from[$0] }, to: used.map { to[$0] }) < limit else { return nil }
            return f
        }
        let all = Array(from.indices)
        if let f = fit(all) { return (f, all) }
        // At most nine dots, so trying every choice is quick.
        var best: (fit: Homography, used: [Int], error: Double)?
        for size in stride(from: all.count - 1, through: 7, by: -1) {
            for mask in 0..<(1 << all.count) where mask.nonzeroBitCount == size {
                let used = all.filter { mask & (1 << $0) != 0 }
                guard let f = fit(used) else { continue }
                let error = f.worstError(from: used.map { from[$0] }, to: used.map { to[$0] })
                if error < best?.error ?? .infinity { best = (f, used, error) }
            }
            if let best { return (best.fit, best.used) }
        }
        // The whole bottom row can land on furniture or the floor. The two rows above it are enough.
        // A lagging projector can't pass this: its first dot in each row is always wrong.
        let upper = all.filter { to[$0].y < 0.7 }
        if upper.count == 6, let f = fit(upper) { return (f, upper) }
        return nil
    }
}

/// Gaussian elimination on an n × (n+1) augmented matrix.
func solveLinear(_ input: [[Double]]) -> [Double]? {
    var m = input
    let n = m.count
    for col in 0..<n {
        let pivot = (col..<n).max { abs(m[$0][col]) < abs(m[$1][col]) }!
        guard abs(m[pivot][col]) > 1e-12 else { return nil }
        m.swapAt(col, pivot)
        for row in 0..<n where row != col {
            let f = m[row][col] / m[col][col]
            for k in col...n { m[row][k] -= f * m[col][k] }
        }
    }
    return (0..<n).map { m[$0][n] / m[$0][$0] }
}

/// Everything learned about the empty room.
public struct WallMap: Sendable {
    public var intrinsics: Intrinsics
    public var plane: WallPlane
    public var toWall: Homography
    /// Lens position in camera space. Starts as the phone's own position.
    public var projector: SIMD3<Double> = .zero

    public init(intrinsics: Intrinsics, plane: WallPlane, toWall: Homography) {
        self.intrinsics = intrinsics; self.plane = plane; self.toWall = toWall
    }

    /// Where the projector throws this point's shadow, in camera space.
    public func shadowInRoom(of p: SIMD3<Double>) -> SIMD3<Double>? {
        let from = plane.distance(projector), at = plane.distance(p)
        guard from > 0.3, at < from - 0.2 else { return nil }
        return projector + (p - projector) * (from / (from - at))
    }

    /// The same shadow, in wall units.
    public func shadow(of p: SIMD3<Double>) -> SIMD2<Double>? {
        guard let hit = shadowInRoom(of: p), hit.z > 0.1 else { return nil }
        return toWall.apply(intrinsics.image(of: hit))
    }

    /// The 3D place on the wall seen at an image point.
    public func wallPoint(at image: SIMD2<Double>) -> SIMD3<Double> {
        let ray = intrinsics.point(at: image, depth: 1)
        return ray * (plane.c / (1 - plane.a * ray.x - plane.b * ray.y))
    }
}

/// The projector's lens relative to its picture, in picture widths:
/// x and y from the top left corner, z out from the wall.
/// A fixed lens keeps these numbers wherever the phone goes.
extension WallMap {
    /// Lens distance over picture width, from the first session (2.53 m and about 2.4 m).
    static let throwRatio = 1.07

    public func roomPoint(ofWall wall: SIMD2<Double>) -> SIMD3<Double> {
        // Newton steps backwards through the picture-to-wall map.
        var p = SIMD2(0.5, 0.5)
        for _ in 0..<20 {
            let f = toWall.apply(p) - wall, e = 1e-5
            let dx = (toWall.apply(p + [e, 0]) - wall - f) / e, dy = (toWall.apply(p + [0, e]) - wall - f) / e
            let det = dx.x * dy.y - dy.x * dx.y
            guard abs(det) > 1e-9 else { break }
            p -= SIMD2(f.x * dy.y - dy.x * f.y, dx.x * f.y - f.x * dx.y) / det
        }
        return wallPoint(at: p)
    }

    public var pictureWidth: Double { simd_distance(roomPoint(ofWall: [0, 0.5]), roomPoint(ofWall: [Wall.aspect, 0.5])) }

    private var axes: (origin: SIMD3<Double>, x: SIMD3<Double>, y: SIMD3<Double>, out: SIMD3<Double>) {
        let origin = roomPoint(ofWall: [0, 0])
        let x = simd_normalize(roomPoint(ofWall: [Wall.aspect, 0]) - origin)
        let out = simd_normalize(SIMD3(plane.a, plane.b, -1))
        return (origin, x, simd_cross(x, out) * (simd_cross(x, out).y < 0 ? -1 : 1), out)
    }

    public var lensInPicture: SIMD3<Double> {
        let f = axes, d = projector - f.origin
        return SIMD3(simd_dot(d, f.x), simd_dot(d, f.y), simd_dot(d, f.out)) / pictureWidth
    }

    public mutating func setLens(inPicture p: SIMD3<Double>) {
        let f = axes, w = pictureWidth
        projector = f.origin + (f.x * p.x + f.y * p.y + f.out * p.z) * w
    }

    /// Centred on the picture, level with the phone beside it, at the usual distance.
    public mutating func guessLens() {
        projector = .zero
        setLens(inPicture: [0.5, lensInPicture.y, Self.throwRatio])
    }
}

/// One moment when a hand's shadow covered a known target.
public struct ShadowSample: Sendable {
    public var hand, target: SIMD3<Double>
    public init(hand: SIMD3<Double>, target: SIMD3<Double>) { self.hand = hand; self.target = target }
}

public enum ProjectorFinder {
    /// Each target-to-hand line passes through the lens, so find where the lines meet.
    /// `error` is the average miss in metres.
    public static func solve(_ samples: [ShadowSample]) -> (position: SIMD3<Double>, error: Double)? {
        guard samples.count >= 2 else { return nil }
        var m = [[Double]](repeating: [0, 0, 0, 0], count: 3)
        let lines = samples.map { ($0.target, simd_normalize($0.hand - $0.target)) }
        for (a, d) in lines {
            for i in 0..<3 {
                for j in 0..<3 {
                    let v = (i == j ? 1 : 0) - d[i] * d[j]
                    m[i][j] += v
                    m[i][3] += v * a[j]
                }
            }
        }
        guard let s = solveLinear(m) else { return nil }
        let p = SIMD3(s[0], s[1], s[2])
        let error = lines.map { simd_length(simd_cross(p - $0.0, $0.1)) }.reduce(0, +) / Double(lines.count)
        return (p, error)
    }
}

/// Smooths a tracked point and looks slightly ahead to hide the delay.
public struct PointFilter: Sendable {
    var position: SIMD2<Double>?
    var velocity = SIMD2<Double>.zero
    var lastTime = 0.0
    public init() {}

    public mutating func add(_ p: SIMD2<Double>, time: Double) {
        let dt = time - lastTime
        guard let old = position, dt > 0, dt < 0.3 else {
            position = p; velocity = .zero; lastTime = time; return
        }
        let new = old + (p - old) * (1 - exp(-dt / 0.04))
        velocity += ((new - old) / dt - velocity) * (1 - exp(-dt / 0.08))
        position = new; lastTime = time
    }

    /// Nil once the point has been missing for a third of a second.
    public func predicted(at time: Double, lead: Double) -> SIMD2<Double>? {
        guard let position, time - lastTime < 0.33 else { return nil }
        return position + velocity * min(max(0, time - lastTime + lead), 0.2)
    }
}
