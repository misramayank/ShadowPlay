import ShadowPlayCore
import SwiftUI
import simd

extension WallView {
    private static let wood = Color(red: 0.80, green: 0.56, blue: 0.32), darkWood = Color(red: 0.62, green: 0.40, blue: 0.21)
    private static let glass = Color(red: 0.62, green: 0.86, blue: 0.98), frost = Color(red: 0.70, green: 0.90, blue: 1.0)
    private static let clay = Color(red: 0.86, green: 0.46, blue: 0.28), brick = Color(red: 0.84, green: 0.40, blue: 0.32)

    func smashGame(_ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        typealias T = SmashGame.Tuning
        let game = model.smash
        for t in game.things {
            var layer = g
            let c = at(t.centre)
            layer.translateBy(x: c.x, y: c.y)
            layer.scaleBy(x: unit, y: unit)
            // Pops up when new, and shakes when hit.
            let grow = min(1, t.age / 0.35), size = reduceMotion ? 1 : grow * (1 + 0.25 * sin(.pi * grow))
            layer.opacity = grow
            layer.translateBy(x: 0, y: T.half.y)
            layer.scaleBy(x: size, y: size)
            if !reduceMotion, t.sinceBlow < 0.4 { layer.rotate(by: .radians(0.06 * sin(t.sinceBlow * 45) * (1 - t.sinceBlow / 0.4))) }
            layer.translateBy(x: 0, y: -T.half.y)
            thing(t, &layer)
            for (i, blow) in t.blows.enumerated() { crack(blow, seed: t.id * 7 + i, pot: t.kind == .pot, dark: t.kind != .window && t.kind != .ice, &layer) }
        }
        for b in game.broken { pieces(b, &g, at, unit) }
        if let hand = game.hand { hammer(hand, game.angle, &g, at, unit) }
    }

    private func thing(_ t: SmashGame.Thing, _ g: inout GraphicsContext) {
        let half = SmashGame.Tuning.half, whole = CGRect(x: -half.x, y: -half.y, width: 2 * half.x, height: 2 * half.y)
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ colour: Color) {
            g.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: r), with: .color(colour))
        }
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ colour: Color) {
            g.fill(Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)), with: .color(colour))
        }
        switch t.kind {
        case .window:
            g.fill(Path(roundedRect: whole, cornerRadius: 0.02), with: .color(.white))
            for x in [-0.085, 0.085] {
                for y in [-0.09, 0.09] {
                    box(x, y, 0.145, 0.155, 0.008, Self.glass)
                    var shine = Path()
                    shine.move(to: CGPoint(x: x - 0.045, y: y + 0.02)); shine.addLine(to: CGPoint(x: x + 0.01, y: y - 0.045))
                    g.stroke(shine, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 0.012, lineCap: .round))
                }
            }
            box(0, half.y - 0.005, 2 * half.x + 0.05, 0.03, 0.01, Self.colours[4])
        case .ice:
            // The toy shows through the ice.
            g.fill(Path(roundedRect: whole, cornerRadius: 0.045), with: .color(Self.frost))
            g.draw(Image("Toy\(t.toy)"), in: CGRect(x: -0.11, y: -0.10, width: 0.22, height: 0.22))
            g.fill(Path(roundedRect: whole, cornerRadius: 0.045), with: .color(Self.frost.opacity(0.45)))
            g.stroke(Path(roundedRect: whole.insetBy(dx: 0.012, dy: 0.012), cornerRadius: 0.035), with: .color(.white), lineWidth: 0.014)
            box(-0.11, -0.12, 0.07, 0.022, 0.011, .white)
        case .crate:
            g.fill(Path(roundedRect: whole, cornerRadius: 0.015), with: .color(Self.darkWood))
            for i in 0..<4 { box(0, -0.147 + Double(i) * 0.098, 0.36, 0.088, 0.008, Self.wood) }
            for x in [-0.155, 0.155] { box(x, 0, 0.05, 0.40, 0.008, Color(red: 0.88, green: 0.66, blue: 0.40)) }
            for x in [-0.155, 0.155] { for y in [-0.15, 0.15] { oval(x, y, 0.018, 0.018, Self.darkWood) } }
        case .bricks:
            g.fill(Path(roundedRect: whole, cornerRadius: 0.01), with: .color(Color(red: 0.93, green: 0.88, blue: 0.82)))
            var wall = g
            wall.clip(to: Path(roundedRect: whole.insetBy(dx: 0.006, dy: 0.006), cornerRadius: 0.008))
            for row in 0..<5 {
                for i in -2...2 {
                    let x = Double(i) * 0.135 + (row.isMultiple(of: 2) ? 0 : 0.067), y = -0.16 + Double(row) * 0.08
                    wall.fill(Path(roundedRect: CGRect(x: x - 0.061, y: y - 0.034, width: 0.122, height: 0.068), cornerRadius: 0.006),
                              with: .color((i + row).isMultiple(of: 3) ? Color(red: 0.90, green: 0.50, blue: 0.38) : Self.brick))
                }
            }
        case .pot:
            box(0, -0.06, 0.016, 0.16, 0.006, Self.colours[2])
            oval(-0.045, -0.03, 0.08, 0.035, Self.colours[2]); oval(0.045, -0.05, 0.08, 0.035, Self.colours[2])
            for i in 0..<6 {
                let a = Double(i) / 6 * 2 * .pi
                oval(0.045 * cos(a), -0.145 + 0.045 * sin(a), 0.055, 0.055, Self.colours[3])
            }
            oval(0, -0.145, 0.05, 0.05, Self.colours[1])
            var pot = Path()
            pot.addLines([CGPoint(x: -0.13, y: 0.04), CGPoint(x: 0.13, y: 0.04), CGPoint(x: 0.095, y: 0.20), CGPoint(x: -0.095, y: 0.20)])
            pot.closeSubpath()
            g.fill(pot, with: .color(Self.clay))
            box(0, 0.03, 0.30, 0.055, 0.012, Color(red: 0.92, green: 0.55, blue: 0.36))
        }
    }

    /// Jagged lines out of the place that was hit.
    private func crack(_ p: SIMD2<Double>, seed: Int, pot: Bool, dark: Bool, _ g: inout GraphicsContext) {
        let half = SmashGame.Tuning.half
        var inside = g
        // Only the clay of the pot cracks, not the air around the flower.
        var shape = Path(roundedRect: CGRect(x: -half.x, y: -half.y, width: 2 * half.x, height: 2 * half.y), cornerRadius: 0.02)
        if pot {
            shape = Path()
            shape.addLines([CGPoint(x: -0.15, y: 0.003), CGPoint(x: 0.15, y: 0.003), CGPoint(x: 0.15, y: 0.057), CGPoint(x: 0.12, y: 0.057),
                            CGPoint(x: 0.095, y: 0.20), CGPoint(x: -0.095, y: 0.20), CGPoint(x: -0.12, y: 0.057), CGPoint(x: -0.15, y: 0.057)])
            shape.closeSubpath()
        }
        inside.clip(to: shape)
        let p = pot ? SIMD2(p.x * 0.7, 0.10 + p.y * 0.4) : p
        var lines = Path()
        for ray in 0..<8 {
            let wild = Double((seed * 31 + ray * 17) % 11) / 11, a = (Double(ray) + 0.7 * wild) / 8 * 2 * .pi, long = 0.10 + 0.13 * wild
            lines.move(to: CGPoint(x: p.x, y: p.y))
            for k in 1...4 {
                let far = long * Double(k) / 4, bend = a + (k.isMultiple(of: 2) ? 0.22 : -0.22)
                lines.addLine(to: CGPoint(x: p.x + far * cos(bend), y: p.y + far * sin(bend)))
            }
        }
        let style = StrokeStyle(lineWidth: 0.008, lineCap: .round, lineJoin: .round)
        inside.stroke(lines, with: .color(dark ? Color(red: 0.30, green: 0.20, blue: 0.16) : Color(red: 0.24, green: 0.46, blue: 0.66)), style: style)
        inside.fill(Path(ellipseIn: CGRect(x: p.x - 0.014, y: p.y - 0.014, width: 0.028, height: 0.028)),
                    with: .color(dark ? Color(red: 0.30, green: 0.20, blue: 0.16) : .white))
    }

    private func pieces(_ b: SmashGame.Broken, _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let colours: [Color] = switch b.kind {
        case .window: [Self.glass, .white, Self.frost]
        case .ice: [Self.frost, .white, Self.glass]
        case .crate: [Self.wood, Self.darkWood, Self.wood]
        case .bricks: [Self.brick, Color(red: 0.90, green: 0.50, blue: 0.38), Self.brick]
        case .pot: [Self.clay, Self.colours[3], Self.colours[2]]
        }
        let floor = SmashGame.Tuning.height + SmashGame.Tuning.half.y + 0.05
        // The toy hops out, lands and drives off across the wider side.
        let hop = min(1, b.age / 0.8), drive = max(0, b.age - 1.0), way = b.centre.x > Wall.aspect / 2 ? -1.0 : 1.0
        let c = at([b.centre.x + way * (0.15 * drive + 0.45 * drive * drive), floor - 0.24 * sin(.pi * hop) - 0.1 * (1 - hop)]), w = 0.21 * unit
        var toy = g
        toy.translateBy(x: c.x, y: c.y)
        toy.scaleBy(x: way, y: 1)
        toy.draw(Image("Toy\(b.toy)"), in: CGRect(x: -w / 2, y: -w * 0.85, width: w, height: w))

        guard b.age < 1.5 else { return }
        for i in 0..<24 {
            let n = Double(i), a = n * 2.4, wild = Double((i * 7) % 5) / 4
            let from = SIMD2(0.14 * cos(a) * (0.4 + 0.6 * wild), 0.15 * sin(a) * (0.4 + 0.6 * wild))
            var p = b.centre + from + SIMD2(from.x * 3.2, from.y * 2 - 0.35 - 0.2 * wild) * b.age + SIMD2(0, 0.95 * b.age * b.age)
            p.y = min(p.y, floor)
            var bit = g
            let q = at(p), r = 0.022 + 0.020 * wild
            bit.opacity = min(1, (1.5 - b.age) * 2.5)
            bit.translateBy(x: q.x, y: q.y)
            bit.scaleBy(x: unit, y: unit)
            if !reduceMotion { bit.rotate(by: .radians(n + (p.y < floor ? b.age * (i.isMultiple(of: 2) ? 6 : -6) : 0))) }
            var shard = Path()
            if b.kind == .crate || b.kind == .bricks {
                shard.addRoundedRect(in: CGRect(x: -r * 1.3, y: -r * 0.6, width: r * 2.6, height: r * 1.2), cornerSize: CGSize(width: 0.004, height: 0.004))
            } else {
                shard.addLines([CGPoint(x: -r, y: r * 0.7), CGPoint(x: r, y: r * 0.4), CGPoint(x: -r * 0.2, y: -r)])
                shard.closeSubpath()
            }
            bit.fill(shard, with: .color(colours[i % 3]))
        }
    }

    /// A big soft toy hammer. The handle starts at his hand, so he seems to hold it.
    private func hammer(_ hand: SIMD2<Double>, _ angle: Double, _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let c = at(hand), long = SmashGame.Tuning.handle
        var h = g
        h.translateBy(x: c.x, y: c.y)
        h.scaleBy(x: unit, y: unit)
        h.rotate(by: .radians(angle))
        func box(_ x: Double, _ y: Double, _ w: Double, _ height: Double, _ r: Double, _ colour: Color) {
            h.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - height / 2, width: w, height: height), cornerRadius: r), with: .color(colour))
        }
        box(0, -long / 2 + 0.02, 0.040, long + 0.08, 0.018, .white)
        box(0, -long / 2 + 0.02, 0.028, long + 0.07, 0.014, Self.colours[1])
        box(0, -long, 0.212, 0.132, 0.034, .white)
        box(0, -long, 0.20, 0.12, 0.030, Self.colours[0])
        for x in [-0.085, 0.085] { box(x, -long, 0.035, 0.13, 0.014, Self.colours[4]) }
        box(0, -long, 0.05, 0.12, 0, Color(red: 0.97, green: 0.42, blue: 0.36))
    }
}
