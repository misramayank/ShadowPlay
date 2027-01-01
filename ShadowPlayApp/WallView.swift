import ShadowPlayCore
import SwiftUI
import simd

/// The projected picture. Also shown small on the phone.
struct WallView: View {
    let model: PlayModel
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    static let colours: [Color] = [
        Color(red: 0.91, green: 0.26, blue: 0.21), Color(red: 1.0, green: 0.76, blue: 0.10),
        Color(red: 0.18, green: 0.62, blue: 0.32), Color(red: 0.55, green: 0.27, blue: 0.68),
        Color(red: 0.98, green: 0.50, blue: 0.13)
    ]

    /// In the order of `DrawGame.pots`.
    static let paints: [Color] = [colours[0], colours[4], colours[1], colours[2], Color(red: 0.10, green: 0.30, blue: 0.80), colours[3]]

    private var summary: String {
        switch model.mode {
        case .pop: "Game picture, \(model.game.floaters.count) balloons and bubbles"
        case .jigsaw: "Jigsaw, \(model.jigsaw.placed.count) of \(model.jigsaw.board.count) pieces placed"
        case .snow: "Snow over a Christmas picture, \(Int(model.snow.progress * 100)) percent swept"
        case .smash: "A toy hammer and three things to break, \(model.smash.smashed) broken"
        case .race: "A racing car on a winding road"
        case .zoom: "Cars racing past, \(model.zoom.leaps) leaps"
        case .draw: "Drawing with six paint pots and a rainbow pot"
        }
    }

    var body: some View {
        Canvas { g, size in
            let unit = size.height
            let sx = size.width / Wall.aspect
            func at(_ p: SIMD2<Double>) -> CGPoint { CGPoint(x: p.x * sx, y: p.y * unit) }
            func circle(_ p: SIMD2<Double>, _ r: Double) -> Path {
                Path(ellipseIn: CGRect(x: at(p).x - r * sx, y: at(p).y - r * unit, width: 2 * r * sx, height: 2 * r * unit))
            }
            let all = Path(CGRect(origin: .zero, size: size))

            switch model.content {
            case .black:
                g.fill(all, with: .color(.black))
            case .dot(let p):
                g.fill(all, with: .color(.black))
                g.fill(circle(p, 0.045), with: .color(.white))
            case .target(let p, let progress):
                g.fill(all, with: .color(sky))
                g.fill(circle(p, 0.05), with: .color(Self.colours[0]))
                // Wide enough to stay visible around a fist's shadow.
                g.stroke(circle(p, 0.15), with: .color(.white.opacity(0.4)), lineWidth: 0.02 * unit)
                var arc = Path()
                arc.addArc(center: at(p), radius: 0.15 * unit, startAngle: .degrees(-90),
                           endAngle: .degrees(-90 + 360 * progress), clockwise: false)
                g.stroke(arc, with: .color(.white), style: StrokeStyle(lineWidth: 0.03 * unit, lineCap: .round))
                blackout(&g, at, unit)
            case .game:
                if model.mode != .snow, model.mode != .race { scenery(&g, size, at, unit) }
                switch model.mode {
                case .jigsaw:
                    jigsawGame(&g, at, unit)
                case .snow:
                    snowGame(&g, size, circle, at, unit)
                case .smash:
                    smashGame(&g, at, unit)
                case .race:
                    raceGame(&g, size, at, unit)
                case .zoom:
                    zoomGame(&g, size, circle, at, unit)
                case .draw:
                    g.fill(all, with: .color(.white.opacity(0.35 * model.brightness)))
                    painting(&g, circle, at, unit)
                case .pop:
                    for v in model.game.vehicles { vehicle(v, &g, circle, at, unit) }
                    for toy in model.game.toys { self.toy(toy, &g, at, unit) }
                    for f in model.game.floaters {
                        if f.kind == .bubble { bubble(f, &g, at, unit) } else { balloon(f, &g, at, unit: unit, sx: sx) }
                    }
                    for burst in model.bursts { self.burst(burst, &g, circle, unit) }
                    bar(&g, at, unit)
                    if model.game.partyLeft > 0 { jigsaw(&g, at, unit) }
                }
                for p in model.demoShadow { g.fill(circle(p, 0.03), with: .color(.black.opacity(0.7))) }
                if model.showDots {
                    // Rings, because a dot in the middle would land on the hand instead of the wall.
                    for (id, p) in model.handDots {
                        g.stroke(circle(p, 0.075), with: .color(id.hasSuffix("L") ? .white : .yellow), lineWidth: 0.014 * unit)
                    }
                }
                if model.paused || model.outside { g.fill(all, with: .color(.black.opacity(0.55))) }
                blackout(&g, at, unit)
            }
        }
        .background(.black)
        .accessibilityElement()
        .accessibilityLabel(summary)
    }

    private var sky: Color { Color(hue: 0.56, saturation: 0.45, brightness: model.brightness) }

    private func painting(_ g: inout GraphicsContext, _ circle: (SIMD2<Double>, Double) -> Path,
                          _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let style = StrokeStyle(lineWidth: DrawGame.Tuning.line * unit, lineCap: .round, lineJoin: .round)
        func rainbowDot(_ p: SIMD2<Double>, _ r: Double) {
            for (i, paint) in Self.paints.enumerated() {
                g.fill(circle(p, r * (1 - Double(i) / Double(Self.paints.count))), with: .color(paint))
            }
        }
        let thin = StrokeStyle(lineWidth: DrawGame.Tuning.band * 1.15 * unit, lineCap: .round, lineJoin: .round)
        for stroke in model.drawing.strokes {
            if stroke.colour == DrawGame.Tuning.rainbow {
                if stroke.points.count == 1 { rainbowDot(stroke.points[0], DrawGame.Tuning.band * 3); continue }
                for (i, band) in stroke.bands.enumerated() {
                    var line = Path()
                    line.addLines(band.map(at))
                    g.stroke(line, with: .color(Self.paints[i]), style: thin)
                }
                continue
            }
            let colour = GraphicsContext.Shading.color(Self.paints[stroke.colour])
            if stroke.points.count == 1 { g.fill(circle(stroke.points[0], DrawGame.Tuning.line / 2), with: colour); continue }
            var line = Path()
            line.addLines(stroke.points.map(at))
            g.stroke(line, with: colour, style: style)
        }
        // The wipe button, with a ring that fills while it is held.
        let button = DrawGame.wipe, size = DrawGame.Tuning.potRadius
        g.fill(circle(button, size + 0.008), with: .color(.white))
        var icon = g.resolve(Image(systemName: "arrow.counterclockwise"))
        icon.shading = .color(Color(red: 0.25, green: 0.35, blue: 0.45))
        let c = at(button), half = size * 0.62 * unit
        g.draw(icon, in: CGRect(x: c.x - half, y: c.y - half, width: 2 * half, height: 2 * half))
        if model.drawing.wiping > 0 {
            var ring = Path()
            ring.addArc(center: c, radius: size * unit, startAngle: .degrees(-90),
                        endAngle: .degrees(-90 + 360 * model.drawing.wiping), clockwise: false)
            g.stroke(ring, with: .color(Self.colours[4]), style: StrokeStyle(lineWidth: 0.016 * unit, lineCap: .round))
        }
        for (i, p) in DrawGame.pots.enumerated() {
            let chosen = i == model.drawing.colour, r = DrawGame.Tuning.potRadius * (chosen ? 1.12 : 1)
            g.fill(circle(p, r + (chosen ? 0.014 : 0.008)), with: .color(.white))
            if i == DrawGame.Tuning.rainbow { rainbowDot(p, r) } else { g.fill(circle(p, r), with: .color(Self.paints[i])) }
        }
    }

    private func blackout(_ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        guard model.headBlackout else { return }
        for p in model.patches {
            let c = at(p.wall), r = p.radius * 1.3 * unit
            let shade = Gradient(stops: [.init(color: .black.opacity(p.opacity), location: 0.75), .init(color: .clear, location: 1)])
            g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                   with: .radialGradient(shade, center: c, startRadius: 0, endRadius: r))
        }
    }

    private func scenery(_ g: inout GraphicsContext, _ size: CGSize, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        g.draw(Image("Background"), in: CGRect(origin: .zero, size: size))
        if model.partyGlow > 0.01 {
            for (i, colour) in [Color.red, .orange, .yellow, .green, .blue, .purple].enumerated() {
                var arc = Path()
                arc.addArc(center: at([Wall.aspect / 2, 0.95]), radius: (0.76 - Double(i) * 0.035) * unit,
                           startAngle: .degrees(180), endAngle: .degrees(180 + 180 * model.partyGlow), clockwise: false)
                g.stroke(arc, with: .color(colour.opacity(0.45)), lineWidth: 0.036 * unit)
            }
        }
        let drift = reduceMotion ? 0 : model.clock * 0.008
        for (i, c) in [(0.2, 0.2, 1.0), (0.9, 0.3, 0.75), (1.55, 0.17, 1.15)].enumerated() {
            let span = Wall.aspect + 0.6
            let x = (c.0 + drift * (1 + Double(i) * 0.3) + 0.3).truncatingRemainder(dividingBy: span) - 0.3
            var cloud = Path()
            for (dx, dy, r) in [(-0.09, 0.012, 0.042), (-0.035, -0.018, 0.058), (0.035, -0.008, 0.052), (0.09, 0.015, 0.038)] {
                let p = at([x + dx * c.2, c.1 + dy * c.2]), q = r * c.2 * unit
                cloud.addEllipse(in: CGRect(x: p.x - q, y: p.y - q, width: 2 * q, height: 2 * q))
            }
            g.fill(cloud, with: .color(.white.opacity(0.55)))
        }
        if let x = model.truck {
            let bob = reduceMotion ? 0 : 0.003 * sin(model.clock * 14)
            picture(model.truckIsFire ? "Vehicle_fireTruck" : "Vehicle_dumpTruck", at: [x, 0.88 + bob], width: model.truckIsFire ? 0.36 : 0.3, angle: 0, &g, at, unit)
        }
        // Dimming only the scenery keeps the balloons bright.
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity((1 - model.brightness) * 0.8)))
    }

    private func vehicle(_ v: Vehicle, _ g: inout GraphicsContext, _ circle: (SIMD2<Double>, Double) -> Path,
                         _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let way = v.speed < 0 ? -1.0 : 1.0
        let bob = reduceMotion || v.hop > 0 ? 0 : 0.003 * sin(model.clock * 14 + Double(v.id))
        // Pictures differ in height, so stand each one on the road.
        let image = g.resolve(Image("Vehicle_\(v.kind.rawValue)"))
        let w = v.kind.width * unit, h = w * image.size.height / max(1, image.size.width)
        var layer = g
        let ground = at([v.x, Vehicle.road - v.hop + bob])
        layer.translateBy(x: ground.x, y: ground.y - h / 2)
        layer.scaleBy(x: way, y: 1)
        if !reduceMotion { layer.rotate(by: .radians(-v.hop * 1.6)) }
        layer.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))

        // Racers leave speed lines.
        if v.kind.isRacer, !reduceMotion {
            for i in 0..<3 {
                let y = Vehicle.road - v.hop - 0.03 - Double(i) * 0.03, back = v.x - way * (v.kind.width / 2 + 0.02)
                var line = Path()
                line.move(to: at([back, y]))
                line.addLine(to: at([back - way * (0.07 + 0.025 * sin(model.clock * 20 + Double(i) * 2)), y]))
                g.stroke(line, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 0.006 * unit, lineCap: .round))
            }
        }
        // Touched: the fire truck sprays water ahead from its ladder.
        guard v.kind == .fireTruck, v.rest > 0 else { return }
        let age = 0.6 - v.rest
        for i in 0..<16 {
            let s = age * 1.7 - Double(i) * 0.035
            guard s > 0, s < 0.75 else { continue }
            let p = SIMD2(v.x + way * (0.08 + s * 0.75), Vehicle.road - v.hop - 0.2 - s * 0.75 + s * s * 1.25)
            g.fill(circle(p, 0.011 + 0.006 * Double(i % 3)), with: .color(Color(red: 0.25, green: 0.6, blue: 0.95).opacity(0.85)))
        }
    }

    func picture(_ name: String, at p: SIMD2<Double>, width: Double, angle: Double, opacity: Double = 1,
                         _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let image = g.resolve(Image(name))
        let w = width * unit, h = w * image.size.height / max(1, image.size.width)
        var layer = g
        layer.opacity = opacity
        layer.translateBy(x: at(p).x, y: at(p).y)
        layer.rotate(by: .radians(angle))
        layer.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
    }

    private func toy(_ t: Toy, _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let grow = min(1, 0.4 + t.age * 4), fade = min(1, (BalloonGame.Tuning.toyLife - t.age) / 1.2)
        picture("Toy\(t.look)", at: t.position, width: BalloonGame.Tuning.toyRadius * 2.7 * grow, angle: t.angle, opacity: max(0, fade), &g, at, unit)
    }

    /// Fills towards the star, then a party starts. Drawn at the top, out of his reach.
    private func bar(_ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let left = at([0.34, 0.045]), right = at([Wall.aspect - 0.34, 0.095])
        let frame = CGRect(x: left.x, y: left.y, width: right.x - left.x, height: right.y - left.y)
        g.fill(Path(roundedRect: frame.insetBy(dx: -0.01 * unit, dy: -0.01 * unit), cornerRadius: 0.035 * unit), with: .color(.white.opacity(0.9)))
        g.fill(Path(roundedRect: frame, cornerRadius: 0.025 * unit), with: .color(Color(red: 0.62, green: 0.76, blue: 0.84)))
        let width = max(frame.height, frame.width * model.barLevel)
        g.fill(Path(roundedRect: CGRect(x: frame.minX, y: frame.minY, width: width, height: frame.height), cornerRadius: 0.025 * unit),
               with: .linearGradient(Gradient(colors: [Self.colours[4], Self.colours[1]]), startPoint: frame.origin,
                                     endPoint: CGPoint(x: frame.maxX, y: frame.minY)))
        let swell = reduceMotion ? 0 : model.partyGlow * 0.1 * sin(model.clock * 5)
        picture("Star", at: [Wall.aspect - 0.33, 0.07], width: 0.14 * (1 + swell), angle: 0, &g, at, unit)
    }

    /// The fire truck puzzle: two by two, with the newest piece dropping in.
    private func jigsaw(_ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let w = 0.33 * unit, h = 0.22 * unit
        let corner = CGPoint(x: at([Wall.aspect / 2, 0]).x - w, y: 0.15 * unit)
        let whole = CGRect(x: corner.x, y: corner.y, width: 2 * w, height: 2 * h)
        let have = model.game.puzzlePieces
        var layer = g
        layer.opacity = min(1, model.game.partyLeft / 0.6)
        layer.fill(Path(roundedRect: whole.insetBy(dx: -0.02 * unit, dy: -0.02 * unit), cornerRadius: 0.02 * unit), with: .color(.white.opacity(0.92)))
        for i in 0..<4 {
            let shape = jigsawPiece(i, columns: 2, rows: 2, size: whole.size).applying(CGAffineTransform(translationX: corner.x, y: corner.y))
            guard i < have else {
                layer.fill(shape, with: .color(Color(red: 0.80, green: 0.86, blue: 0.90)))
                layer.stroke(shape, with: .color(.white), lineWidth: 0.006 * unit)
                continue
            }
            // The newest piece falls from above and settles.
            let t = i == have - 1 ? model.pieceDrop : 1
            var one = layer
            if !reduceMotion { one.translateBy(x: 0, y: -0.35 * unit * pow(1 - t, 3)) }
            one.opacity = min(1, t * 3) * layer.opacity
            var cut = one
            cut.clip(to: shape)
            cut.draw(Image("Puzzle\((model.game.parties - 1) / 4 % JigsawGame.Tuning.pictures)"), in: whole)
            // Finished: the joins disappear.
            if have < 4 || t < 1 { one.stroke(shape, with: .color(.white.opacity(0.9)), lineWidth: 0.006 * unit) }
        }
    }

    private func burst(_ b: Burst, _ g: inout GraphicsContext, _ circle: (SIMD2<Double>, Double) -> Path, _ unit: Double) {
        let t = (model.clock - b.start) / 0.6, c = b.pop.position, r = b.pop.radius
        let colour = b.pop.kind == .bubble ? Color.white : Self.colours[b.pop.colour % Self.colours.count]
        if reduceMotion || b.pop.kind == .bubble {
            g.stroke(circle(c, r * (1 + 0.6 * t)), with: .color(colour.opacity(1 - t)), lineWidth: 0.01 * unit)
            return
        }
        let count = b.pop.kind == .giant ? 24 : 12
        for i in 0..<count {
            let a = Double(i) / Double(count) * 2 * .pi
            let far = r * (0.6 + (1.5 + 0.5 * Double(i % 3)) * (1 - pow(1 - t, 3)))
            let bit = i.isMultiple(of: 2) ? colour : Self.colours[i % Self.colours.count]
            g.fill(circle(c + SIMD2(cos(a), sin(a) + t * t * 0.8) * far, 0.016 * (1 - t)), with: .color(bit))
        }
    }

    private func bubble(_ f: Floater, _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let c = at(f.position), w = f.radius * unit * (1 + 0.06 * sin(model.clock * 4 + f.phase)), h = f.radius * unit * 2 - w
        let shape = Path(ellipseIn: CGRect(x: c.x - w, y: c.y - h, width: 2 * w, height: 2 * h))
        g.fill(shape, with: .radialGradient(Gradient(colors: [.white.opacity(0.08), .white.opacity(0.5)]), center: c, startRadius: 0, endRadius: w))
        g.stroke(shape, with: .color(.white.opacity(0.95)), lineWidth: 0.005 * unit)
        g.fill(Path(ellipseIn: CGRect(x: c.x - w * 0.55, y: c.y - h * 0.6, width: w * 0.4, height: h * 0.3)), with: .color(.white))
    }

    private func balloon(_ b: Floater, _ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, unit: Double, sx: Double) {
        let c = at(b.position), r = b.radius
        let colour = Self.colours[b.colour % Self.colours.count]
        var string = Path()
        string.move(to: CGPoint(x: c.x, y: c.y + r * 1.1 * unit))
        string.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r * 2.3 * unit),
                            control: CGPoint(x: c.x + r * 0.35 * sx, y: c.y + r * 1.7 * unit))
        g.stroke(string, with: .color(.white.opacity(0.8)), lineWidth: 0.006 * unit)
        var knot = Path()
        knot.move(to: CGPoint(x: c.x, y: c.y + r * 1.02 * unit))
        knot.addLine(to: CGPoint(x: c.x - r * 0.14 * sx, y: c.y + r * 1.22 * unit))
        knot.addLine(to: CGPoint(x: c.x + r * 0.14 * sx, y: c.y + r * 1.22 * unit))
        g.fill(knot, with: .color(colour))
        g.fill(Path(ellipseIn: CGRect(x: c.x - r * sx, y: c.y - r * 1.1 * unit, width: 2 * r * sx, height: 2.2 * r * unit)),
               with: .color(colour))
        g.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.55 * sx, y: c.y - r * 0.75 * unit, width: r * 0.35 * sx, height: r * 0.5 * unit)),
               with: .color(.white.opacity(0.55)))
    }
}
