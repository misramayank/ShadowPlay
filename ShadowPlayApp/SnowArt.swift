import ShadowPlayCore
import SwiftUI
import simd

extension WallView {
    private static let snowVehicles = ["tow", "sportsCar", "ambulance", "dumpTruck", "digger", "fireTruck", "bus"]

    /// A Christmas scene under a layer of snow.
    func snowGame(_ g: inout GraphicsContext, _ size: CGSize, _ circle: (SIMD2<Double>, Double) -> Path,
                  _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let game = model.snow, all = Path(CGRect(origin: .zero, size: size))
        let party = game.celebrating > 0, gone = SnowGame.Tuning.celebration - game.celebrating
        func shape(_ points: [SIMD2<Double>]) -> Path { var p = Path(); p.addLines(points.map(at)); p.closeSubpath(); return p }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Path {
            Path(CGRect(x: at([x, y]).x, y: at([x, y]).y, width: w * unit, height: h * unit))
        }

        // Sky, hills and ground.
        g.fill(all, with: .linearGradient(Gradient(colors: [Color(red: 0.45, green: 0.72, blue: 0.92), Color(red: 0.74, green: 0.88, blue: 0.97)]),
                                          startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        g.fill(circle([0.35, 1.25], 0.62), with: .color(Color(red: 0.80, green: 0.90, blue: 0.98)))
        g.fill(circle([1.45, 1.35], 0.72), with: .color(Color(red: 0.84, green: 0.92, blue: 0.99)))
        g.fill(box(0, 0.84, Wall.aspect, 0.16), with: .color(Color(red: 0.91, green: 0.96, blue: 1)))

        // The tree, with baubles that glow slowly once it is uncovered.
        let green = Color(red: 0.13, green: 0.52, blue: 0.30), x = game.x(of: .tree)
        g.fill(box(x - 0.03, 0.80, 0.06, 0.08), with: .color(Color(red: 0.50, green: 0.33, blue: 0.20)))
        for (top, bottom, half) in [(0.52, 0.81, 0.24), (0.37, 0.64, 0.19), (0.24, 0.47, 0.14)] {
            g.fill(shape([[x, top], [x + half, bottom], [x - half, bottom]]), with: .color(green))
            g.stroke(shape([[x - half, bottom], [x + half, bottom]]), with: .color(.white), style: StrokeStyle(lineWidth: 0.018 * unit, lineCap: .round))
        }
        let baubles: [SIMD2<Double>] = [[-0.04, 0.41], [0.06, 0.43], [-0.10, 0.58], [0.0, 0.55], [0.10, 0.59], [-0.15, 0.75], [-0.05, 0.71], [0.06, 0.74], [0.15, 0.76]]
        for (i, b) in baubles.enumerated() {
            let p = b + [x, 0], colour = Self.colours[[0, 1, 3, 4][i % 4]]
            if party {
                let glow = reduceMotion ? 0.4 : 0.35 + 0.25 * sin(model.clock * 2 + Double(i) * 1.3)
                g.fill(circle(p, 0.038), with: .color(.yellow.opacity(glow)))
            }
            g.fill(circle(p, 0.022), with: .color(colour))
        }
        picture("Star", at: [x, 0.22], width: 0.15, angle: 0, &g, at, unit)
        // The snowman.
        let man = game.x(of: .snowman), coal = Color(red: 0.20, green: 0.24, blue: 0.30)
        for (y, r) in [(0.80, 0.125), (0.62, 0.092), (0.47, 0.07)] {
            g.fill(circle([man, y], r + 0.006), with: .color(Color(red: 0.62, green: 0.76, blue: 0.88)))
            g.fill(circle([man, y], r), with: .color(.white))
        }
        g.fill(box(man - 0.075, 0.525, 0.15, 0.032), with: .color(Self.colours[0]))
        g.fill(box(man + 0.02, 0.535, 0.035, 0.11), with: .color(Self.colours[0]))
        for p in [SIMD2(-0.025, 0.455), SIMD2(0.025, 0.455), SIMD2(0, 0.61), SIMD2(0, 0.66)] { g.fill(circle(p + [man, 0], 0.01), with: .color(coal)) }
        g.fill(shape([[man, 0.465], [man - 0.07, 0.482], [man, 0.49]]), with: .color(Self.colours[4]))
        g.fill(box(man - 0.075, 0.395, 0.15, 0.02), with: .color(coal))
        g.fill(box(man - 0.048, 0.32, 0.096, 0.08), with: .color(coal))

        // The truck. At the end it drives away.
        let image = g.resolve(Image("Vehicle_\(Self.snowVehicles[game.picture % Self.snowVehicles.count])"))
        let w = 0.62 * unit, h = w * image.size.height / max(1, image.size.width)
        let leaving = max(0, gone - 8.5), bob = party && !reduceMotion ? 0.005 * sin(model.clock * 12) : 0
        let way = game.facesLeft ? -1.0 : 1.0
        let wheels = at([game.x(of: .truck) + (party ? way * leaving * leaving * 0.2 : 0), 0.95 + bob])
        var truck = g
        truck.translateBy(x: wheels.x, y: wheels.y)
        truck.scaleBy(x: way, y: 1)
        truck.draw(image, in: CGRect(x: -w / 2, y: -h, width: w, height: h))

        // The gifts. Touched, the lid flies off and a toy car hops out and drives away.
        for (i, gift) in game.gifts.enumerated() {
            let wrap = Self.colours[[0, 3, 4][min(i, 2)]], ribbon = Self.colours[1], size = SnowGame.Gift.size
            let age = gift.opened, wiggle = age == nil && gift.seen > 0 && !reduceMotion ? 0.05 * sin(model.clock * 5 + Double(i) * 2) : 0
            var box = g
            let foot = at([gift.x, SnowGame.Gift.ground - gift.height])
            box.translateBy(x: foot.x, y: foot.y)
            box.scaleBy(x: unit, y: unit)
            box.rotate(by: .radians(wiggle))
            box.fill(Path(CGRect(x: -size.x / 2, y: -size.y, width: size.x, height: size.y)), with: .color(wrap))
            box.fill(Path(CGRect(x: -0.014, y: -size.y, width: 0.028, height: size.y)), with: .color(ribbon))
            var lid = box
            if let age {
                lid.opacity = max(0, 1 - age / 1.2)
                lid.translateBy(x: 0.10 * age * (gift.drivesLeft ? 1 : -1), y: -0.32 * age + 0.16 * age * age)
                if !reduceMotion { lid.rotate(by: .radians(age * (gift.drivesLeft ? 2.2 : -2.2))) }
                // The dark inside.
                box.fill(Path(ellipseIn: CGRect(x: -size.x / 2, y: -size.y - 0.014, width: size.x, height: 0.028)), with: .color(.black.opacity(0.35)))
            }
            lid.fill(Path(roundedRect: CGRect(x: -size.x / 2 - 0.01, y: -size.y - 0.01, width: size.x + 0.02, height: 0.035), cornerRadius: 0.006), with: .color(wrap))
            lid.fill(Path(CGRect(x: -0.014, y: -size.y - 0.01, width: 0.028, height: 0.035)), with: .color(ribbon))
            for side in [-1.0, 1.0] {
                lid.fill(Path(ellipseIn: CGRect(x: side * 0.024 - 0.022, y: -size.y - 0.042, width: 0.044, height: 0.032)), with: .color(ribbon))
            }
        }
        for gift in game.gifts {
            guard let car = gift.car else { continue }
            let w = 0.19 * unit, c = at(car)
            var toy = g
            toy.translateBy(x: c.x, y: c.y)
            toy.scaleBy(x: gift.drivesLeft ? -1 : 1, y: 1)
            // Toy pictures are square, with space above and below the car.
            toy.draw(Image("Toy\(gift.toy)"), in: CGRect(x: -w / 2, y: -w * 0.85, width: w, height: w))
        }

        // Dimming the scene and the snow together keeps his shadow easy to see.
        if game.snowOpacity > 0 {
            var snow = Path()
            let columns = SnowGame.Tuning.columns, cw = size.width / Double(columns), ch = size.height / Double(SnowGame.Tuning.rows)
            for row in 0..<SnowGame.Tuning.rows {
                var start: Int?
                for c in 0...columns {
                    let on = c < columns && game.covered[row * columns + c]
                    if on, start == nil { start = c }
                    if !on, let s = start {
                        // Rows overlap with round ends, which gives a soft, lumpy edge.
                        let r = CGRect(x: Double(s) * cw, y: Double(row) * ch, width: Double(c - s) * cw, height: ch).insetBy(dx: -cw * 0.45, dy: -ch * 0.45)
                        snow.addRoundedRect(in: r, cornerSize: CGSize(width: ch * 0.9, height: ch * 0.9))
                        start = nil
                    }
                }
            }
            var layer = g
            layer.opacity = game.snowOpacity
            layer.fill(snow, with: .color(Color(red: 0.95, green: 0.975, blue: 1)))
        }
        if let s = game.santa { santa(x: s.x, goesLeft: s.goesLeft, &g, at, unit) }
        if !reduceMotion {
            for i in 0..<26 {
                let n = Double(i), speed = 0.05 + 0.012 * Double(i % 4)
                let y = (n * 0.137 + model.clock * speed).truncatingRemainder(dividingBy: 1.1) - 0.05
                let fx = (n * 0.317).truncatingRemainder(dividingBy: Wall.aspect) + 0.03 * sin(model.clock * 0.8 + n)
                g.fill(circle([fx, y], 0.007 + 0.003 * Double(i % 3)), with: .color(Color(red: 0.70, green: 0.84, blue: 0.96)))
            }
        }
        g.fill(all, with: .color(.black.opacity((1 - model.brightness) * 0.8)))
    }
}
