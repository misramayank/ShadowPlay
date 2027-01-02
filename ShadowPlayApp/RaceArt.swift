import ShadowPlayCore
import SwiftUI
import simd

extension WallView {
    /// The view from behind the car, like the old console racers. Bright all over, so his shadow shows.
    func raceGame(_ g: inout GraphicsContext, _ size: CGSize, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        typealias T = RaceGame.Tuning
        let game = model.race, all = CGRect(origin: .zero, size: size), half = game.roadHalf
        /// A point beside the road's middle, this far from the eye.
        func spot(_ side: Double, _ ahead: Double) -> CGPoint {
            at(RaceGame.project(game.road(at: game.distance + ahead - 1) + side, ahead: ahead))
        }
        func strip(_ a: Double, _ b: Double, _ near: Double, _ far: Double) -> Path {
            var p = Path()
            p.addLines([spot(a, near), spot(b, near), spot(b, far), spot(a, far)])
            p.closeSubpath()
            return p
        }

        // Sky and hills, which slide a little with the bends ahead.
        g.fill(Path(all), with: .linearGradient(Gradient(colors: [Color(red: 0.42, green: 0.73, blue: 0.95), Color(red: 0.80, green: 0.92, blue: 0.98)]),
                                                startPoint: .zero, endPoint: CGPoint(x: 0, y: T.horizon * unit)))
        // The land far away changes as the car goes through a gate.
        let passed = (game.distance / T.gateEvery).rounded() * T.gateEvery
        let turn = min(1, max(0, (game.distance - passed + 3) / 6)), slide = -0.12 * game.road(at: game.distance + 6)
        let behind = game.place(at: passed - 1), coming = game.place(at: passed + 1)
        if behind == coming || turn == 1 {
            raceHorizon(coming, &g, at, unit, slide)
        } else {
            for (place, show) in [(behind, 1 - turn), (coming, turn)] where show > 0 {
                var far = g
                far.opacity = show
                far.drawLayer { raceHorizon(place, &$0, at, unit, slide) }
            }
        }
        g.fill(Path(CGRect(x: 0, y: T.horizon * unit, width: size.width, height: size.height)),
               with: .color(Self.raceGround(game.place(at: game.distance + T.view))[0]))

        // The road in short pieces, far to near. Stripes rushing closer show the speed.
        let long = 0.6, nearest = 0.42, eye = game.distance - 1
        let first = Int(((eye + nearest) / long).rounded(.down)), last = Int((eye + T.view) / long)
        for i in stride(from: last, through: first, by: -1) {
            let near = max(nearest, Double(i) * long - eye), far = Double(i + 1) * long - eye
            guard far > near else { continue }
            let odd = !i.isMultiple(of: 2)
            let top = spot(0, far).y, bottom = spot(0, near).y
            g.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top + 0.5)),
                   with: .color(Self.raceGround(game.place(at: Double(i) * long))[odd ? 1 : 0]))
            let kerb = odd ? Color.white : Self.colours[0]
            g.fill(strip(-half - 0.05, half + 0.05, near, far), with: .color(kerb))
            g.fill(strip(-half, half, near, far), with: .color(odd ? Color(red: 0.72, green: 0.74, blue: 0.79) : Color(red: 0.69, green: 0.71, blue: 0.76)))
            if odd { g.fill(strip(-0.014, 0.014, near, far), with: .color(.white)) }
        }

        // Things beside the road, ramps and props, far to near, with the car among them.
        enum Item { case tree(Int, Double), prop(RaceGame.Prop), ramp(Double), car }
        let gap = 1.7
        var items: [(ahead: Double, item: Item)] = [(1, .car)]
        for i in Int((eye + 0.55) / gap)...Int((eye + 20) / gap) {
            for side in [-1.0, 1.0] { items.append((Double(i) * gap - eye, .tree(i, side))) }
        }
        items += game.props.map { ($0.z - eye, .prop($0)) }
        // A ramp is always under the car, never in front of it.
        items += game.ramps.map { (max(1.001, $0 - eye), .ramp($0 - eye)) }
        var pictures: [String: GraphicsContext.ResolvedImage] = [:]
        for (ahead, item) in items.sorted(by: { $0.ahead > $1.ahead }) where ahead > 0.55 && ahead < 20 {
            let s = unit / ahead
            // Fades in from afar, and out as it passes.
            let show = min(1, (20 - ahead) / 4, (ahead - 0.55) / 0.25)
            switch item {
            case .car:
                raceCar(&g, at, unit)
            case .prop(let prop):
                var layer = g
                layer.opacity = show
                let foot = spot(prop.side * (half + T.propOut), ahead)
                layer.translateBy(x: foot.x, y: foot.y)
                layer.scaleBy(x: s, y: s)
                raceProp(prop.kind, &layer)
            case .ramp(let top):
                guard top > 0.55 else { continue }
                var layer = g
                layer.opacity = min(1, (20 - top) / 4, (top - 0.55) / 0.25)
                /// A point on the slope: 0 at the foot, 1 at the top end.
                func slope(_ side: Double, _ up: Double) -> CGPoint {
                    let ahead = max(0.45, top - T.rampLong * (1 - up)), p = spot(side, ahead)
                    let high = T.rampHigh * (1 - (top - ahead) / T.rampLong)
                    return CGPoint(x: p.x, y: p.y - high * unit / ahead)
                }
                func shape(_ points: [(Double, Double)], _ colour: Color) {
                    var p = Path()
                    p.addLines(points.map { slope($0.0, $0.1) })
                    p.closeSubpath()
                    layer.fill(p, with: .color(colour))
                }
                let w = T.rampHalf
                shape([(-w, 0), (w, 0), (w, 1), (-w, 1)], .white)
                shape([(-w + 0.02, 0), (w - 0.02, 0), (w - 0.02, 1), (-w + 0.02, 1)], Self.colours[4])
                // Arrows pointing up it.
                for low in [0.06, 0.36, 0.66] {
                    shape([(-0.10, low), (0, low + 0.16), (0.10, low), (0.10, low + 0.14), (0, low + 0.30), (-0.10, low + 0.14)], Self.colours[1])
                }
            case .tree(let i, let side) where game.place(at: Double(i) * gap) == .beach:
                let foot = spot(side * (half + 0.48), ahead)
                var layer = g
                layer.opacity = show
                layer.translateBy(x: foot.x, y: foot.y)
                layer.scaleBy(x: side * s, y: s)
                Self.beachThing((i + (side > 0 ? 3 : 0)) % 6, &layer)
            case .tree(let i, let side) where game.place(at: Double(i) * gap) != .country:
                let things = Self.raceThings(game.place(at: Double(i) * gap))
                let thing = things[(i + (side > 0 ? 3 : 0)) % things.count]
                let image = pictures[thing.name] ?? g.resolve(Image(thing.name))
                pictures[thing.name] = image
                let w = thing.high * image.size.width / max(1, image.size.height)
                // The near edge keeps clear of the props.
                let foot = spot(side * (half + 0.31 + w / 2), ahead)
                var layer = g
                layer.opacity = show
                layer.translateBy(x: foot.x, y: foot.y)
                layer.scaleBy(x: side * s, y: s)
                layer.draw(image, in: CGRect(x: -w / 2, y: -thing.high, width: w, height: thing.high))
            case .tree(let i, let side):
                let wobble = Double((i * 7 + (side > 0 ? 3 : 0)) % 5) * 0.09
                let foot = spot(side * (half + 0.42 + wobble), ahead)
                var tree = g
                tree.opacity = show
                tree.fill(Path(CGRect(x: foot.x - 0.018 * s, y: foot.y - 0.12 * s, width: 0.036 * s, height: 0.12 * s)), with: .color(Color(red: 0.58, green: 0.40, blue: 0.26)))
                for (dx, dy, r) in [(-0.05, 0.16, 0.065), (0.05, 0.16, 0.065), (0.0, 0.23, 0.075)] {
                    tree.fill(Path(ellipseIn: CGRect(x: foot.x + (dx - r) * s, y: foot.y - (dy + r) * s, width: 2 * r * s, height: 2 * r * s)),
                              with: .color(Color(red: 0.25, green: 0.64, blue: 0.36)))
                }
            }
        }
        for burst in game.bursts { raceBurst(burst, &g, at, unit) }
        // The next gate: a striped arch over the road.
        let gate = (Double(Int(game.distance / T.gateEvery)) + 1) * T.gateEvery - game.distance + 1
        if gate < 18, gate > 1 {
            let a = spot(-half - 0.09, gate), b = spot(half + 0.09, gate), s = unit / gate
            var arch = g
            arch.opacity = min(1, (18 - gate) / 3)
            for p in [a, b] { arch.fill(Path(CGRect(x: p.x - 0.015 * s, y: p.y - 0.5 * s, width: 0.03 * s, height: 0.5 * s)), with: .color(.white)) }
            let w = (b.x - a.x + 0.03 * s) / 10
            for i in 0..<10 {
                arch.fill(Path(CGRect(x: a.x - 0.015 * s + Double(i) * w, y: a.y - 0.5 * s, width: w + 0.5, height: 0.1 * s)),
                          with: .color(Self.colours[i % Self.colours.count]))
            }
        }
        g.fill(Path(all), with: .color(.black.opacity((1 - model.brightness) * 0.8)))
    }

    /// Two stripes of ground for each place, mid-bright so his shadow shows.
    private static func raceGround(_ place: RaceGame.Place) -> [Color] {
        switch place {
        case .country: [Color(red: 0.52, green: 0.80, blue: 0.38), Color(red: 0.58, green: 0.85, blue: 0.43)]
        case .city: [Color(red: 0.80, green: 0.78, blue: 0.74), Color(red: 0.86, green: 0.84, blue: 0.80)]
        case .farm: [Color(red: 0.91, green: 0.78, blue: 0.40), Color(red: 0.95, green: 0.84, blue: 0.48)]
        case .site: [Color(red: 0.86, green: 0.67, blue: 0.46), Color(red: 0.90, green: 0.73, blue: 0.53)]
        case .beach: [Color(red: 0.96, green: 0.87, blue: 0.64), Color(red: 0.98, green: 0.91, blue: 0.71)]
        }
    }

    /// Big and small things in turn, with their heights in picture heights.
    private static func raceThings(_ place: RaceGame.Place) -> [(name: String, high: Double)] {
        switch place {
        case .country, .beach: []
        case .city: [("RaceCity0", 0.95), ("RaceCity4", 0.42), ("RaceCity2", 0.40), ("RaceCity1", 0.85), ("RaceCity5", 0.38), ("RaceCity3", 0.60)]
        case .farm: [("RaceFarm0", 0.46), ("RaceFarm1", 0.19), ("RaceFarm4", 0.60), ("RaceFarm3", 0.25), ("RaceFarm2", 0.14), ("RaceFarm5", 0.52)]
        case .site: [("RaceSite0", 0.95), ("RaceSite5", 0.14), ("RaceSite1", 0.50), ("RaceSite2", 0.18), ("RaceSite4", 0.34), ("RaceSite3", 0.15)]
        }
    }

    /// Palms, a hut, a lighthouse, an umbrella and a ball. Foot at the origin, in picture heights.
    private static func beachThing(_ i: Int, _ g: inout GraphicsContext) {
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ colour: Color) {
            g.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: r), with: .color(colour))
        }
        func shape(_ points: [(Double, Double)], _ colour: Color) {
            var p = Path()
            p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            p.closeSubpath()
            g.fill(p, with: .color(colour))
        }
        let wood = Color(red: 0.66, green: 0.46, blue: 0.29), blue = Color(red: 0.25, green: 0.60, blue: 0.88)
        switch i {
        case 0, 3:
            var trunk = Path()
            trunk.move(to: .zero)
            trunk.addQuadCurve(to: CGPoint(x: -0.05, y: -0.46), control: CGPoint(x: 0.05, y: -0.25))
            g.stroke(trunk, with: .color(wood), style: StrokeStyle(lineWidth: 0.038, lineCap: .round))
            // Leaves hang in arcs from the top.
            for (x, y, up) in [(-0.21, 0.07, 0.10), (-0.17, -0.06, 0.12), (0.17, 0.07, 0.10), (0.13, -0.06, 0.12), (-0.03, -0.15, 0.06)] {
                let top = CGPoint(x: -0.05, y: -0.47), tip = CGPoint(x: -0.05 + x, y: -0.47 + y)
                var leaf = Path()
                leaf.move(to: top)
                leaf.addQuadCurve(to: tip, control: CGPoint(x: top.x + x * 0.55, y: top.y - up))
                leaf.addQuadCurve(to: top, control: CGPoint(x: top.x + x * 0.45, y: top.y - up + 0.085))
                g.fill(leaf, with: .color(up > 0.11 ? Color(red: 0.36, green: 0.74, blue: 0.38) : Color(red: 0.25, green: 0.64, blue: 0.36)))
            }
            for x in [-0.07, -0.03] { g.fill(Path(ellipseIn: CGRect(x: x - 0.019, y: -0.475, width: 0.038, height: 0.038)), with: .color(Color(red: 0.50, green: 0.33, blue: 0.20))) }
        case 1, 5:
            // The ball.
            let ball = Path(ellipseIn: CGRect(x: -0.07, y: -0.14, width: 0.14, height: 0.14))
            g.fill(ball, with: .color(.white))
            var inside = g
            inside.clip(to: ball)
            for (k, colour) in [colours[0], colours[1], blue].enumerated() {
                let a = Double(k) * 2 * .pi / 3 + (i == 1 ? 0.3 : 1.2)
                var slice = Path()
                slice.move(to: CGPoint(x: 0, y: -0.07))
                slice.addArc(center: CGPoint(x: 0, y: -0.07), radius: 0.1, startAngle: .radians(a), endAngle: .radians(a + .pi / 3), clockwise: false)
                inside.fill(slice, with: .color(colour))
            }
        case 2:
            // The hut.
            for k in 0..<6 { box(-0.125 + 0.05 * Double(k), -0.11, 0.051, 0.22, 0, k.isMultiple(of: 2) ? blue : .white) }
            box(0, -0.075, 0.09, 0.15, 0.01, colours[1])
            shape([(-0.19, -0.21), (0.19, -0.21), (0, -0.34)], colours[0])
        default:
            // The lighthouse, and an umbrella in front of it.
            let wide = { (y: Double) in 0.085 - 0.06 * y }
            for k in 0..<5 {
                let low = Double(k) * 0.11, high = low + 0.11
                shape([(-wide(low), -low), (wide(low), -low), (wide(high), -high), (-wide(high), -high)], k.isMultiple(of: 2) ? colours[0] : .white)
            }
            box(0, -0.56, 0.14, 0.02, 0.005, Color(red: 0.45, green: 0.52, blue: 0.60))
            box(0, -0.60, 0.07, 0.07, 0.005, colours[1])
            shape([(-0.06, -0.63), (0.06, -0.63), (0, -0.70)], colours[0])
            box(0.14, -0.11, 0.010, 0.22, 0.004, wood)
            for (k, colour) in [colours[4], Color.white, colours[4], .white, colours[4]].enumerated() {
                var part = Path()
                part.move(to: CGPoint(x: 0.14, y: -0.30))
                part.addQuadCurve(to: CGPoint(x: 0.02 + 0.048 * Double(k), y: -0.18), control: CGPoint(x: 0.14 + 0.05 * (Double(k) - 2.5), y: -0.27))
                part.addLine(to: CGPoint(x: 0.068 + 0.048 * Double(k), y: -0.18))
                part.addQuadCurve(to: CGPoint(x: 0.14, y: -0.30), control: CGPoint(x: 0.14 + 0.05 * (Double(k) - 1.5), y: -0.27))
                g.fill(part, with: .color(colour))
            }
        }
    }

    /// The land far away, in pale flat shapes.
    private func raceHorizon(_ place: RaceGame.Place, _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double, _ slide: Double) {
        let horizon = RaceGame.Tuning.horizon
        func hills(_ back: Color, _ front: Color) {
            for (x, r, c) in [(0.25, 0.42, back), (1.45, 0.50, back), (0.85, 0.36, front)] {
                let m = at([x + slide, horizon + r * 0.78])
                g.fill(Path(ellipseIn: CGRect(x: m.x - r * 1.3 * unit, y: m.y - r * unit, width: 2.6 * r * unit, height: 2 * r * unit)), with: .color(c))
            }
        }
        func block(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color) {
            let p = at([x + slide, horizon - y - h])
            g.fill(Path(CGRect(x: p.x, y: p.y, width: w * unit, height: h * unit)), with: .color(c))
        }
        switch place {
        case .country: hills(Color(red: 0.55, green: 0.78, blue: 0.62), Color(red: 0.63, green: 0.84, blue: 0.64))
        case .farm: hills(Color(red: 0.72, green: 0.83, blue: 0.50), Color(red: 0.93, green: 0.85, blue: 0.55))
        case .city:
            for i in 0..<20 {
                let pale = i.isMultiple(of: 2)
                block(-0.12 + Double(i) * 0.1, 0, 0.115, 0.06 + 0.035 * Double((i * 5) % 4),
                      pale ? Color(red: 0.62, green: 0.74, blue: 0.86) : Color(red: 0.70, green: 0.80, blue: 0.89))
            }
        case .beach:
            // The sea, with sails on it.
            block(-1, 0, 4, 0.085, Color(red: 0.24, green: 0.62, blue: 0.86))
            block(-1, 0, 4, 0.018, Color(red: 0.62, green: 0.86, blue: 0.95))
            for (x, colour) in [(0.35, Self.colours[0]), (1.02, Color.white), (1.48, Self.colours[1])] {
                let foot = at([x + slide, horizon - 0.06])
                var sail = Path()
                sail.addLines([foot, CGPoint(x: foot.x, y: foot.y - 0.10 * unit), CGPoint(x: foot.x + 0.06 * unit, y: foot.y)])
                sail.closeSubpath()
                g.fill(sail, with: .color(colour))
                block(x - 0.03, 0.045, 0.10, 0.014, Color(red: 0.58, green: 0.40, blue: 0.26))
            }
        case .site:
            hills(Color(red: 0.90, green: 0.78, blue: 0.60), Color(red: 0.94, green: 0.84, blue: 0.67))
            let steel = Color(red: 0.93, green: 0.72, blue: 0.36)
            for (x, high, way) in [(0.18, 0.20, 1.0), (1.12, 0.17, -1.0), (1.58, 0.21, -1.0)] {
                block(x, 0, 0.012, high, steel)
                block(way > 0 ? x - 0.05 : x - 0.15, high - 0.02, 0.212, 0.012, steel)
                block(x + way * 0.12, high - 0.08, 0.004, 0.06, steel)
            }
        }
    }

    private func raceCar(_ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        typealias T = RaceGame.Tuning
        let game = model.race, foot = at([Wall.aspect / 2 + game.x, T.wheels])
        var c = g
        c.translateBy(x: foot.x, y: foot.y)
        c.scaleBy(x: unit, y: unit)
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ colour: Color) {
            c.fill(Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)), with: .color(colour))
        }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ colour: Color) {
            c.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: r), with: .color(colour))
        }
        // In the air its shadow stays on the road and shrinks.
        let small = 1 - 1.3 * game.lift
        oval(0, game.air == nil ? -game.lift : 0, 0.34 * small, 0.035 * small, .black.opacity(0.2))
        c.translateBy(x: 0, y: -game.lift)
        // A crash, one of five ways. Then it hops back to the road.
        if let t = game.crash {
            let tumble = min(1, t / T.tumble), back = min(1, max(0, t - T.tumble) / T.comeBack)
            let smooth = tumble * tumble * (3 - 2 * tumble), way = game.crashTurn
            if game.crashKind == .splash {
                let pond = min(1, tumble * 4) * (1 - back)
                oval(0, 0.005, 0.50 * pond, 0.10 * pond, Color(red: 0.30, green: 0.66, blue: 0.94))
                oval(0, 0.002, 0.36 * pond, 0.06 * pond, Color(red: 0.55, green: 0.82, blue: 0.98))
                for i in 0..<14 {
                    let a = (Double(i) / 13 - 0.5) * 2.6, high = 0.30 + 0.10 * Double(i % 3)
                    let drop = 0.022 * (1 - tumble)
                    oval(sin(a) * 0.34 * tumble, -cos(a) * high * 4 * tumble * (1 - tumble), 2 * drop, 2.4 * drop, Color(red: 0.36, green: 0.70, blue: 0.96))
                }
            } else {
                for i in 0..<9 {
                    let a = Double(i) / 9 * 2 * .pi, far = 0.06 + 0.22 * tumble
                    oval(cos(a) * far, -0.05 + sin(a) * far * 0.5, 0.11, 0.10, .white.opacity(0.85 * (1 - tumble)))
                }
            }
            let hop = switch game.crashKind {
            case .flip, .over: 0.17 * sin(.pi * tumble)
            case .top: 0.05 * sin(.pi * tumble)
            case .roll: 0.15 * (1 - tumble) * abs(sin(3 * .pi * tumble))
            case .splash: 0.03 * sin(5 * .pi * tumble) * (1 - tumble)
            }
            c.translateBy(x: 0, y: -hop - 0.10 * sin(.pi * back) - 0.08)
            if !reduceMotion {
                switch game.crashKind {
                case .flip: c.rotate(by: .radians(way * 2 * .pi * smooth))
                // Head over heels, seen from behind.
                case .over: c.scaleBy(x: 1, y: cos(2 * .pi * smooth))
                case .top: c.scaleBy(x: cos(6 * .pi * (1 - (1 - tumble) * (1 - tumble))), y: 1)
                case .roll: c.rotate(by: .radians(way * 4 * .pi * (1 - (1 - tumble) * (1 - tumble))))
                case .splash: c.rotate(by: .radians(0.16 * sin(5 * .pi * tumble) * (1 - tumble)))
                }
            }
            c.translateBy(x: 0, y: 0.08)
        } else if let t = game.air {
            // A happy waggle.
            if !reduceMotion { c.rotate(by: .radians(0.13 * sin(2 * .pi * t / T.airTime))) }
        } else if !reduceMotion {
            c.translateBy(x: 0, y: 0.002 * sin(model.clock * 40))
            c.rotate(by: .radians(0.10 * game.steer))
        }
        let red = Self.colours[0], deep = Color(red: 0.72, green: 0.16, blue: 0.14)
        let tyre = Color(red: 0.22, green: 0.24, blue: 0.30), yellow = Self.colours[1]
        // Front wheels peep out on the side it steers to.
        for side in [-1.0, 1.0] { box(side * 0.105 + game.steer * 0.02, -0.062, 0.035, 0.05, 0.01, tyre) }
        // Body, seat and helmet.
        box(0, -0.055, 0.17, 0.07, 0.03, red)
        box(0, -0.095, 0.09, 0.07, 0.03, deep)
        oval(game.steer * 0.008, -0.135, 0.062, 0.062, yellow)
        box(game.steer * 0.008, -0.135, 0.016, 0.06, 0.006, .white)
        // Big back wheels.
        for side in [-1.0, 1.0] {
            box(side * 0.135, -0.05, 0.075, 0.10, 0.02, tyre)
            box(side * 0.135, -0.05, 0.03, 0.10, 0.008, Color(red: 0.36, green: 0.39, blue: 0.46))
        }
        // The wing, and a light in the middle.
        for side in [-1.0, 1.0] { box(side * 0.05, -0.085, 0.012, 0.05, 0.003, deep) }
        box(0, -0.112, 0.25, 0.028, 0.008, yellow)
        for side in [-1.0, 1.0] { box(side * 0.125, -0.105, 0.014, 0.055, 0.005, red) }
        oval(0, -0.045, 0.026, 0.026, yellow)
    }

    private static let hay = Color(red: 0.95, green: 0.78, blue: 0.32), straw = Color(red: 0.82, green: 0.60, blue: 0.20)
    private static let water = Color(red: 0.30, green: 0.68, blue: 0.96), steel = Color(red: 0.36, green: 0.58, blue: 0.62)
    private static let sand = Color(red: 0.89, green: 0.68, blue: 0.36), wetSand = Color(red: 0.76, green: 0.54, blue: 0.27)
    private static let leafColours = [colours[4], colours[0], colours[1]]

    /// Drawn with its foot at the origin, in picture heights.
    private func raceProp(_ kind: RaceGame.Prop.Kind, _ g: inout GraphicsContext) {
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ colour: Color) {
            g.fill(Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)), with: .color(colour))
        }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ colour: Color) {
            g.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: r), with: .color(colour))
        }
        switch kind {
        case .hay:
            box(0, -0.055, 0.20, 0.11, 0.02, Self.hay)
            for x in [-0.05, 0.05] { box(x, -0.055, 0.010, 0.11, 0, Self.straw) }
            for y in [-0.08, -0.05, -0.025] { box(0, y, 0.17, 0.004, 0, Self.straw.opacity(0.6)) }
        case .tyres:
            for i in 0..<4 {
                let y = -0.02 - Double(i) * 0.036
                box(0, y, 0.15, 0.038, 0.017, i.isMultiple(of: 2) ? Self.colours[0] : .white)
                box(0, y, 0.15, 0.006, 0, Color(red: 0.36, green: 0.39, blue: 0.46).opacity(0.5))
            }
        case .bin:
            box(0, -0.075, 0.13, 0.15, 0.02, Self.steel)
            for x in [-0.035, 0, 0.035] { box(x, -0.07, 0.010, 0.10, 0.005, Color(red: 0.27, green: 0.46, blue: 0.50)) }
            box(0, -0.155, 0.155, 0.026, 0.012, Color(red: 0.47, green: 0.70, blue: 0.73))
            box(0, -0.176, 0.045, 0.018, 0.008, Color(red: 0.47, green: 0.70, blue: 0.73))
        case .hydrant:
            let red = Self.colours[0], yellow = Self.colours[1]
            box(0, -0.065, 0.075, 0.13, 0.015, red)
            oval(0, -0.13, 0.085, 0.065, red)
            box(0, -0.165, 0.025, 0.022, 0.005, yellow)
            box(0, -0.085, 0.15, 0.035, 0.010, red)
            for side in [-1.0, 1.0] { box(side * 0.073, -0.085, 0.018, 0.046, 0.006, yellow) }
            oval(0, -0.085, 0.040, 0.040, yellow)
            box(0, -0.010, 0.11, 0.022, 0.006, red)
        case .castle:
            box(0, -0.045, 0.17, 0.09, 0.008, Self.sand)
            for x in [-0.08, 0.08] {
                box(x, -0.065, 0.06, 0.13, 0.008, Self.sand)
                for dx in [-0.022, 0, 0.022] { box(x + dx, -0.135, 0.012, 0.018, 0.002, Self.sand) }
                box(x, -0.085, 0.014, 0.028, 0.007, Self.wetSand)
            }
            for x in [-0.03, 0, 0.03] { box(x, -0.095, 0.016, 0.018, 0.002, Self.sand) }
            oval(0, -0.04, 0.045, 0.045, Self.wetSand)
            box(0, -0.02, 0.045, 0.04, 0, Self.wetSand)
            box(0, -0.13, 0.006, 0.08, 0, Color(red: 0.58, green: 0.40, blue: 0.26))
            box(0.025, -0.157, 0.05, 0.028, 0.004, Self.colours[0])
        case .bucket:
            oval(0, -0.006, 0.20, 0.03, Self.sand)
            box(0.085, -0.075, 0.012, 0.12, 0.005, Self.colours[1])
            box(0.085, -0.135, 0.040, 0.014, 0.006, Self.colours[1])
            g.stroke(Path(ellipseIn: CGRect(x: -0.055, y: -0.175, width: 0.11, height: 0.11)), with: .color(.white), lineWidth: 0.008)
            oval(0, -0.115, 0.11, 0.05, Self.sand)
            Self.bucket(&g)
        case .cones:
            for (x, k) in [(-0.06, 0.85), (0.06, 0.85), (0.0, 1.0)] {
                var one = g
                one.translateBy(x: x, y: 0)
                one.scaleBy(x: k, y: k)
                Self.cone(&one)
            }
        case .leaves:
            oval(0, -0.03, 0.24, 0.09, Self.leafColours[0])
            oval(0, -0.06, 0.14, 0.08, Self.leafColours[0])
            for i in 0..<9 {
                let n = Double(i)
                oval(0.09 * sin(n * 2.3), -0.045 + 0.035 * cos(n * 1.7), 0.035, 0.024, Self.leafColours[i % 3])
            }
        }
    }

    /// A seaside bucket with its foot at the origin.
    private static func bucket(_ g: inout GraphicsContext) {
        var p = Path()
        p.addLines([CGPoint(x: -0.042, y: 0), CGPoint(x: 0.042, y: 0), CGPoint(x: 0.06, y: -0.11), CGPoint(x: -0.06, y: -0.11)])
        p.closeSubpath()
        g.fill(p, with: .color(colours[0]))
        g.fill(Path(roundedRect: CGRect(x: -0.066, y: -0.118, width: 0.132, height: 0.018), cornerRadius: 0.008), with: .color(colours[1]))
        g.fill(Path(ellipseIn: CGRect(x: -0.02, y: -0.072, width: 0.04, height: 0.04)), with: .color(.white))
    }

    /// A traffic cone with its foot at the origin.
    private static func cone(_ g: inout GraphicsContext) {
        func part(_ low: Double, _ high: Double, _ colour: Color) {
            func half(_ y: Double) -> Double { 0.045 * (1 - y / 0.15) }
            var p = Path()
            p.addLines([CGPoint(x: -half(low), y: -low), CGPoint(x: half(low), y: -low), CGPoint(x: half(high), y: -high), CGPoint(x: -half(high), y: -high)])
            p.closeSubpath()
            g.fill(p, with: .color(colour))
        }
        part(0.01, 0.135, colours[4])
        part(0.045, 0.08, .white)
        g.fill(Path(roundedRect: CGRect(x: -0.055, y: -0.016, width: 0.11, height: 0.016), cornerRadius: 0.005), with: .color(colours[4]))
    }

    /// Bits fly up and out, then fall.
    private func raceBurst(_ b: RaceGame.Burst, _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        typealias T = RaceGame.Tuning
        let t = b.age / T.burst, count = switch b.kind {
        case .tyres, .cones: 6
        case .bin: 14
        case .hydrant: 34
        case .hay, .leaves, .castle, .bucket: 22
        }
        for i in 0..<count {
            let n = Double(i), a = (n / Double(count - 1) - 0.5) * 2.4, push = 0.55 + 0.35 * Double((i * 5) % 7) / 6
            // Leaves flutter down slowly; tyres bounce heavily.
            let fall = b.kind == .leaves ? 0.55 : 1.0
            let x = b.x + sin(a) * push * b.age * 0.8 + (b.kind == .leaves ? 0.03 * sin(b.age * 7 + n) : 0)
            let y = T.wheels - 0.05 - cos(a) * push * b.age * 1.1 + fall * b.age * b.age
            let p = at([Wall.aspect / 2 + x, min(y, T.wheels + 0.05)])
            var bit = g
            bit.opacity = min(1, (1 - t) * 3)
            bit.translateBy(x: p.x, y: p.y)
            bit.scaleBy(x: unit, y: unit)
            if !reduceMotion { bit.rotate(by: .radians(n + b.age * (n.truncatingRemainder(dividingBy: 2) == 0 ? 7 : -7))) }
            switch b.kind {
            case .hay: bit.fill(Path(roundedRect: CGRect(x: -0.028, y: -0.005, width: 0.056, height: 0.010), cornerRadius: 0.004), with: .color(i.isMultiple(of: 2) ? Self.hay : Self.straw))
            case .leaves: bit.fill(Path(ellipseIn: CGRect(x: -0.021, y: -0.012, width: 0.042, height: 0.024)), with: .color(Self.leafColours[i % 3]))
            case .bin:
                // Cans, paper, a banana skin and the lid.
                switch i == 7 ? 3 : i % 3 {
                case 0: bit.fill(Path(roundedRect: CGRect(x: -0.014, y: -0.022, width: 0.028, height: 0.044), cornerRadius: 0.006), with: .color(Self.colours[i % 2 == 0 ? 0 : 2]))
                case 1: bit.fill(Path(roundedRect: CGRect(x: -0.022, y: -0.018, width: 0.044, height: 0.036), cornerRadius: 0.012), with: .color(.white))
                case 2:
                    var skin = Path()
                    skin.addArc(center: .zero, radius: 0.024, startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
                    bit.stroke(skin, with: .color(Self.colours[1]), style: StrokeStyle(lineWidth: 0.014, lineCap: .round))
                default: bit.fill(Path(roundedRect: CGRect(x: -0.075, y: -0.013, width: 0.15, height: 0.026), cornerRadius: 0.012), with: .color(Self.steel))
                }
            case .hydrant:
                let size = 0.022 + 0.008 * Double(i % 3)
                bit.fill(Path(ellipseIn: CGRect(x: -size, y: -size, width: 2 * size, height: 2 * size)), with: .color(i % 3 == 0 ? Color(red: 0.68, green: 0.88, blue: 1) : Self.water))
            case .cones: Self.cone(&bit)
            case .bucket where i == 11: Self.bucket(&bit)
            case .castle, .bucket:
                let size = 0.014 + 0.007 * Double(i % 4)
                bit.fill(Path(ellipseIn: CGRect(x: -size, y: -size * 0.8, width: 2 * size, height: 1.6 * size)), with: .color(i % 3 == 0 ? Self.wetSand : Self.sand))
            case .tyres: bit.stroke(Path(ellipseIn: CGRect(x: -0.038, y: -0.038, width: 0.076, height: 0.076)), with: .color(i.isMultiple(of: 2) ? Self.colours[0] : .white), lineWidth: 0.026)
            }
        }
    }
}
