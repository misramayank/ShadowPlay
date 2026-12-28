import ShadowPlayCore
import SwiftUI
import simd

/// Outline of one jigsaw piece inside the whole picture, with tabs that fit its neighbours' holes.
func jigsawPiece(_ i: Int, columns: Int, rows: Int, size: CGSize) -> Path {
    let w = size.width / Double(columns), h = size.height / Double(rows), r = min(w, h) * 0.17
    let c = i % columns, row = i / columns
    var shape = Path(CGRect(x: Double(c) * w, y: Double(row) * h, width: w, height: h))
    func join(x: Double, y: Double, dx: Double, dy: Double, mine: Bool) {
        // `mine`: the tab sticks out of this piece, along (dx, dy). Otherwise it is a hole.
        let side = mine ? 1.0 : -1.0
        let centre = CGPoint(x: x + dx * r * 0.6 * side, y: y + dy * r * 0.6 * side)
        let knob = Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
        shape = mine ? shape.union(knob) : shape.subtracting(knob)
    }
    let even = (c + row).isMultiple(of: 2)
    let left = Double(c) * w, top = Double(row) * h
    // Even pieces have tabs left and right and holes above and below; odd ones the opposite.
    if c > 0 { join(x: left, y: top + h / 2, dx: -1, dy: 0, mine: even) }
    if c < columns - 1 { join(x: left + w, y: top + h / 2, dx: 1, dy: 0, mine: even) }
    if row > 0 { join(x: left + w / 2, y: top, dx: 0, dy: -1, mine: !even) }
    if row < rows - 1 { join(x: left + w / 2, y: top + h, dx: 0, dy: 1, mine: !even) }
    return shape
}

extension WallView {
    /// The jigsaw game. Everything sits low, within his reach.
    func jigsawGame(_ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let game = model.jigsaw, b = game.board
        let done = game.celebrating > 0
        // The finished picture swells a little.
        let swell = done && !reduceMotion ? 1 + 0.03 * sin(game.time * 4) : 1
        let middle = at(b.origin + b.size / 2)
        let whole = CGRect(x: middle.x - b.size.x * unit * swell / 2, y: middle.y - b.size.y * unit * swell / 2,
                           width: b.size.x * unit * swell, height: b.size.y * unit * swell)
        let picture = Image("Puzzle\(game.picture)")
        func outline(_ i: Int) -> Path {
            jigsawPiece(i, columns: b.columns, rows: b.rows, size: whole.size)
                .applying(CGAffineTransform(translationX: whole.minX, y: whole.minY))
        }

        g.fill(Path(roundedRect: whole.insetBy(dx: -0.018 * unit, dy: -0.018 * unit), cornerRadius: 0.02 * unit), with: .color(.white.opacity(0.95)))
        // A faint copy shows where each piece goes.
        var ghost = g
        ghost.opacity = 0.3
        ghost.draw(picture, in: whole)
        for i in 0..<b.count { g.stroke(outline(i), with: .color(.white), lineWidth: 0.007 * unit) }
        for i in done ? Array(0..<b.count) : game.placed {
            var cut = g
            cut.clip(to: outline(i))
            cut.draw(picture, in: whole)
            if !done { g.stroke(outline(i), with: .color(.white.opacity(0.8)), lineWidth: 0.004 * unit) }
        }
        guard let loose = game.loose else { return }

        // The empty place breathes slowly to show where the piece belongs.
        let glow = reduceMotion ? 0.8 : 0.6 + 0.35 * sin(game.time * 2.5)
        g.stroke(outline(loose), with: .color(Self.colours[1].opacity(glow)), lineWidth: 0.014 * unit)

        let bob = game.holder == nil && !reduceMotion ? 0.008 * sin(game.time * 2.2) : 0
        let home = at(b.home(loose)), here = at(game.position + SIMD2(0, bob))
        var piece = g
        piece.translateBy(x: here.x - home.x, y: here.y - home.y)
        piece.stroke(outline(loose), with: .color(game.holder == nil ? .white : Self.colours[1]),
                     style: StrokeStyle(lineWidth: 0.028 * unit, lineJoin: .round))
        piece.clip(to: outline(loose))
        piece.draw(picture, in: whole)
    }
}
