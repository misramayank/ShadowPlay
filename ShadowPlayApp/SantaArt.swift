import ShadowPlayCore
import SwiftUI
import simd

extension WallView {
    /// A tiny sleigh crosses the top now and then, left to right and then back.
    func santa(_ g: inout GraphicsContext, _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        let every = 20.0, crossing = 13.0
        let trip = Int(model.clock / every), t = model.clock.truncatingRemainder(dividingBy: every) / crossing
        guard t < 1 else { return }
        let way = trip.isMultiple(of: 2) ? 1.0 : -1.0
        let along = -0.35 + t * (Wall.aspect + 0.7)
        let wave = reduceMotion ? 0 : 0.018 * sin(model.clock * 1.6)
        let middle = at([way > 0 ? along : Wall.aspect - along, 0.13 + wave])
        let brown = Color(red: 0.48, green: 0.31, blue: 0.20), red = Color(red: 0.84, green: 0.16, blue: 0.16)
        let gold = Color(red: 0.95, green: 0.72, blue: 0.20), skin = Color(red: 0.98, green: 0.82, blue: 0.70)

        var s = g
        s.translateBy(x: middle.x, y: middle.y)
        s.scaleBy(x: way * unit, y: unit)
        func dot(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color) {
            s.fill(Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)), with: .color(c))
        }
        func line(_ points: [(Double, Double)], _ c: Color, _ width: Double) {
            var p = Path()
            p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            s.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }

        // Stardust behind.
        for i in 0..<9 {
            let n = Double(i), twinkle = reduceMotion ? 0.7 : 0.55 + 0.35 * sin(model.clock * 3 + n * 2)
            dot(-0.20 - n * 0.022, 0.02 + 0.012 * sin(n * 2.4), 0.011 - n * 0.0008, 0.011 - n * 0.0008, gold.opacity(twinkle * (1 - n / 10)))
        }
        // Reins and three reindeer.
        line([(-0.05, -0.005), (0.19, -0.012)], gold, 0.003)
        for i in 0..<3 {
            let x = 0.035 + Double(i) * 0.07, step = reduceMotion ? 0 : sin(model.clock * 9 + Double(i) * 1.6), y = 0.004 * step
            line([(x - 0.014, y), (x - 0.022 - 0.007 * step, y + 0.028)], brown, 0.005)
            line([(x + 0.012, y), (x + 0.020 + 0.007 * step, y + 0.028)], brown, 0.005)
            dot(x, y, 0.046, 0.021, brown)
            line([(x + 0.017, y - 0.003), (x + 0.026, y - 0.022)], brown, 0.009)
            dot(x + 0.031, y - 0.025, 0.021, 0.013, brown)
            line([(x + 0.025, y - 0.030), (x + 0.020, y - 0.046), (x + 0.029, y - 0.050)], brown, 0.003)
            dot(x + 0.041, y - 0.024, 0.007, 0.007, i == 2 ? .red : Color(red: 0.25, green: 0.16, blue: 0.10))
        }
        // The sack, Santa and the sleigh.
        dot(-0.135, -0.028, 0.052, 0.056, Color(red: 0.62, green: 0.42, blue: 0.24))
        dot(-0.088, -0.022, 0.044, 0.052, red)
        dot(-0.086, -0.053, 0.029, 0.029, skin)
        dot(-0.082, -0.044, 0.027, 0.020, .white)
        line([(-0.099, -0.063), (-0.073, -0.063)], .white, 0.007)
        var hat = Path()
        hat.addLines([CGPoint(x: -0.099, y: -0.066), CGPoint(x: -0.073, y: -0.066), CGPoint(x: -0.101, y: -0.090)])
        hat.closeSubpath()
        s.fill(hat, with: .color(red))
        dot(-0.102, -0.090, 0.010, 0.010, .white)
        var sleigh = Path()
        sleigh.move(to: CGPoint(x: -0.168, y: -0.030))
        sleigh.addQuadCurve(to: CGPoint(x: -0.138, y: 0.022), control: CGPoint(x: -0.166, y: 0.018))
        sleigh.addLine(to: CGPoint(x: -0.064, y: 0.022))
        sleigh.addQuadCurve(to: CGPoint(x: -0.036, y: -0.020), control: CGPoint(x: -0.036, y: 0.016))
        sleigh.addQuadCurve(to: CGPoint(x: -0.168, y: -0.030), control: CGPoint(x: -0.095, y: 0.012))
        s.fill(sleigh, with: .color(red))
        line([(-0.165, 0.038), (-0.050, 0.038), (-0.030, 0.026)], gold, 0.005)
        line([(-0.130, 0.022), (-0.130, 0.038)], gold, 0.004)
        line([(-0.075, 0.022), (-0.075, 0.038)], gold, 0.004)
    }
}
