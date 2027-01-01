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
        let slide = -0.12 * game.road(at: game.distance + 6)
        for (x, r, c) in [(0.25, 0.42, Color(red: 0.55, green: 0.78, blue: 0.62)), (1.45, 0.50, Color(red: 0.55, green: 0.78, blue: 0.62)),
                          (0.85, 0.36, Color(red: 0.63, green: 0.84, blue: 0.64))] {
            let m = at([x + slide, T.horizon + r * 0.78])
            g.fill(Path(ellipseIn: CGRect(x: m.x - r * 1.3 * unit, y: m.y - r * unit, width: 2.6 * r * unit, height: 2 * r * unit)), with: .color(c))
        }
        let grass = [Color(red: 0.52, green: 0.80, blue: 0.38), Color(red: 0.58, green: 0.85, blue: 0.43)]
        g.fill(Path(CGRect(x: 0, y: T.horizon * unit, width: size.width, height: size.height)), with: .color(grass[0]))

        // The road in short pieces, far to near. Stripes rushing closer show the speed.
        let long = 0.6, nearest = 0.42, eye = game.distance - 1
        let first = Int(((eye + nearest) / long).rounded(.down)), last = Int((eye + T.view) / long)
        for i in stride(from: last, through: first, by: -1) {
            let near = max(nearest, Double(i) * long - eye), far = Double(i + 1) * long - eye
            guard far > near else { continue }
            let odd = !i.isMultiple(of: 2)
            if odd {
                let top = spot(0, far).y, bottom = spot(0, near).y
                g.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top + 0.5)), with: .color(grass[1]))
            }
            let kerb = odd ? Color.white : Self.colours[0]
            g.fill(strip(-half - 0.05, half + 0.05, near, far), with: .color(kerb))
            g.fill(strip(-half, half, near, far), with: .color(odd ? Color(red: 0.72, green: 0.74, blue: 0.79) : Color(red: 0.69, green: 0.71, blue: 0.76)))
            if odd { g.fill(strip(-0.014, 0.014, near, far), with: .color(.white)) }
        }

        // Trees and props, far to near, with the car among them.
        enum Item { case tree(Int, Double), prop(RaceGame.Prop), car }
        let gap = 1.7
        var items: [(ahead: Double, item: Item)] = [(1, .car)]
        for i in Int((eye + 0.55) / gap)...Int((eye + 20) / gap) {
            for side in [-1.0, 1.0] { items.append((Double(i) * gap - eye, .tree(i, side))) }
        }
        items += game.props.map { ($0.z - eye, .prop($0)) }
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
        oval(0, 0, 0.34, 0.035, .black.opacity(0.2))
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
        case .leaves:
            oval(0, -0.03, 0.24, 0.09, Self.leafColours[0])
            oval(0, -0.06, 0.14, 0.08, Self.leafColours[0])
            for i in 0..<9 {
                let n = Double(i)
                oval(0.09 * sin(n * 2.3), -0.045 + 0.035 * cos(n * 1.7), 0.035, 0.024, Self.leafColours[i % 3])
            }
        }
    }

    /// Bits fly up and out, then fall.
    private func raceBurst(_ b: RaceGame.Burst, _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        typealias T = RaceGame.Tuning
        let t = b.age / T.burst, count = b.kind == .tyres ? 6 : 22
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
            case .tyres: bit.stroke(Path(ellipseIn: CGRect(x: -0.038, y: -0.038, width: 0.076, height: 0.076)), with: .color(i.isMultiple(of: 2) ? Self.colours[0] : .white), lineWidth: 0.026)
            }
        }
    }
}
