import ShadowPlayCore
import SwiftUI
import simd

extension WallView {
    /// Three pale roads, so his shadow stays easy to see, with cars whizzing along them.
    func zoomGame(_ g: inout GraphicsContext, _ size: CGSize, _ circle: (SIMD2<Double>, Double) -> Path,
                  _ at: (SIMD2<Double>) -> CGPoint, _ unit: Double) {
        for y in ZoomGame.Tuning.roads {
            g.fill(Path(CGRect(x: 0, y: (y - 0.035) * unit, width: size.width, height: 0.055 * unit)),
                   with: .color(Color(red: 0.70, green: 0.74, blue: 0.80).opacity(model.brightness)))
            var dashes = Path()
            dashes.move(to: CGPoint(x: 0, y: (y - 0.008) * unit))
            dashes.addLine(to: CGPoint(x: size.width, y: (y - 0.008) * unit))
            g.stroke(dashes, with: .color(.white.opacity(model.brightness)), style: StrokeStyle(lineWidth: 0.006 * unit, dash: [0.06 * unit, 0.05 * unit]))
        }
        for car in model.zoom.cars {
            let way = car.speed < 0 ? -1.0 : 1.0, width = car.kind.width
            let image = g.resolve(Image("Vehicle_\(car.kind.rawValue)"))
            let w = width * unit, h = w * image.size.height / max(1, image.size.width)
            let wheels = at([car.x, ZoomGame.Tuning.roads[car.road] - car.hop])

            // Speed lines, longer the faster it goes, and stars after a leap.
            let long = reduceMotion ? 0.08 : 0.06 + 0.16 * abs(car.speed)
            for i in 0..<3 {
                let y = ZoomGame.Tuning.roads[car.road] - car.hop - 0.03 - Double(i) * 0.035, back = car.x - way * (width / 2 + 0.02)
                var line = Path()
                line.move(to: at([back, y]))
                line.addLine(to: at([back - way * long * (i == 1 ? 1 : 0.7), y]))
                g.stroke(line, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 0.008 * unit, lineCap: .round))
            }
            if car.boosted {
                for i in 0..<5 {
                    let n = Double(i), p = SIMD2(car.x - way * (width / 2 + 0.05 + n * 0.05), car.centre.y + 0.03 * sin(n * 2.4))
                    g.fill(circle(p, 0.016 - n * 0.002), with: .color(Self.colours[i % Self.colours.count].opacity(1 - n * 0.15)))
                }
            }
            var layer = g
            layer.translateBy(x: wheels.x, y: wheels.y - h / 2)
            layer.scaleBy(x: way, y: 1)
            if !reduceMotion { layer.rotate(by: .radians(-2 * .pi * car.flip)) }
            layer.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        }
    }
}
