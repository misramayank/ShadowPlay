import simd

/// Finds the projected dots in the camera pictures taken during a scan, one picture per dot.
public enum DotFinder {
    /// Each dot is lit in only one picture, so it is compared with the brightest every other picture was at
    /// the same place. A lamp, a reflection or somebody who stepped away shows in several, and cancels out.
    public static func find(_ pictures: [[Float]], dark: [Float], width w: Int, height h: Int) -> [SIMD2<Double>?] {
        var first = dark, second = dark, owner = [Int](repeating: -1, count: w * h)
        for (n, picture) in pictures.enumerated() {
            for i in 0..<(w * h) {
                let v = picture[i]
                if v > first[i] { second[i] = first[i]; first[i] = v; owner[i] = n } else if v > second[i] { second[i] = v }
            }
        }
        return pictures.indices.map { n in
            // Only pixels that are brightest in this picture can belong to its dot.
            var extra = [Float](repeating: 0, count: w * h)
            for i in 0..<(w * h) where owner[i] == n { extra[i] = first[i] - second[i] }
            return spot(extra, w, h)
        }
    }

    /// Middle of the brightest patch. Averaging over a patch ignores thin edges and single noisy pixels.
    private static func spot(_ extra: [Float], _ w: Int, _ h: Int) -> SIMD2<Double>? {
        let r = 2, side = 2 * r + 1
        // Running sums, first along rows and then down columns.
        var rows = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            var sum: Float = 0
            for x in 0..<w {
                sum += extra[y * w + x]
                if x >= side { sum -= extra[y * w + x - side] }
                rows[y * w + x] = sum
            }
        }
        var best: Float = 0, at = SIMD2(0, 0)
        for x in (side - 1)..<w {
            var sum: Float = 0
            for y in 0..<h {
                sum += rows[y * w + x]
                if y >= side { sum -= rows[(y - side) * w + x] }
                if y >= side - 1, sum > best { best = sum; at = SIMD2(x - r, y - r) }
            }
        }
        let level = Double(best) / Double(side * side)
        guard level > 8 else { return nil }
        let reach = w / 16
        var sum = SIMD2<Double>.zero, weight = 0.0
        for y in max(0, at.y - reach)...min(h - 1, at.y + reach) {
            for x in max(0, at.x - reach)...min(w - 1, at.x + reach) {
                let v = Double(extra[y * w + x])
                guard v > level * 0.5 else { continue }
                sum += SIMD2(Double(x) + 0.5, Double(y) + 0.5) * v; weight += v
            }
        }
        return sum / weight / SIMD2(Double(w), Double(h))
    }
}
