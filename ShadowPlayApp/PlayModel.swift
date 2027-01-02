import CoreMotion
import GameCore
import Observation
import QuartzCore
import ShadowPlayCore
import UIKit
import simd

/// What the projector is showing.
enum WallContent: Equatable {
    case black
    case dot(SIMD2<Double>)
    case target(SIMD2<Double>, progress: Double)
    case game
}

struct Burst: Identifiable {
    let id = UUID()
    let pop: Floater
    let start: Double
}

/// A soft black patch over a face that is turned to the projector.
struct FacePatch {
    var wall: SIMD2<Double>
    var radius: Double
    var lastSeen: Double
    var opacity = 0.0
}

@Observable
final class PlayModel {
    static let shared = PlayModel()

    enum Mode: String, CaseIterable { case pop = "Pop", jigsaw = "Jigsaw", draw = "Draw", snow = "Snow", zoom = "Zoom", race = "Race", smash = "Smash" }
    var mode = Mode.pop {
        didSet {
            truck = nil
            if mode == .race, oldValue != .race { newRace() }
            feedback.setSnow(mode == .snow)
            log.write("game: \(mode.rawValue)")
        }
    }
    private(set) var jigsaw: JigsawGame
    private static let piecesKey = "jigsawPieces"
    var puzzlePieces: Int {
        didSet {
            guard puzzlePieces != oldValue else { return }
            UserDefaults.standard.set(puzzlePieces, forKey: Self.piecesKey)
            truck = nil
            jigsaw.resize(to: puzzlePieces, reachTop: reach.top)
        }
    }
    private(set) var drawing = DrawGame()
    private(set) var snow = SnowGame(seed: UInt64.random(in: 1...UInt64.max))
    private(set) var zoom = ZoomGame(seed: UInt64.random(in: 1...UInt64.max))
    private(set) var race = RaceGame(seed: UInt64.random(in: 1...UInt64.max))
    private(set) var smash = SmashGame(seed: UInt64.random(in: 1...UInt64.max))
    @ObservationIgnored private var reach = Reach()
    /// Stands in for a hand when tracking sees an arm but no hand.
    @ObservationIgnored private var tip = PointFilter()
    /// The top of his shadow, often his head. Paints or hammers when no hand or arm is seen.
    @ObservationIgnored private var top = PointFilter()

    enum Phase: Equatable { case setup, scanning, finding(Int), playing }

    private(set) var phase = Phase.setup
    private(set) var content = WallContent.black
    private(set) var message = "Starting the camera…"
    private(set) var isDemo = false
    private(set) var cameraReady = false
    var projectorConnected = false {
        didSet { log.write("projector window \(projectorConnected ? "open" : "closed")") }
    }

    private(set) var game = BalloonGame(seed: UInt64.random(in: 1...UInt64.max))
    private(set) var bursts: [Burst] = []
    private(set) var latest = TrackResult()
    private(set) var handDots: [String: SIMD2<Double>] = [:]
    private(set) var fps = 0.0
    private(set) var patches: [FacePatch] = []
    private(set) var paused = false
    private(set) var outside = false
    /// The phone was turned since the scan, so shadows land in the wrong place.
    private(set) var phoneMoved = false
    private(set) var clock = 0.0
    /// The bar's shown level, which glides to the real one.
    private(set) var barLevel = 0.0
    /// Fades the rainbow in and out.
    private(set) var partyGlow = 0.0
    /// The jigsaw's victory truck. The balloon game has its own, which can be popped.
    private(set) var truck: Double?
    private(set) var truckIsFire = false
    /// 0...1 as the newest jigsaw piece drops into place.
    private(set) var pieceDrop = 0.0
    private(set) var demoShadow: [SIMD2<Double>] = []

    // Controls
    var brightness = 0.85
    var music = true { didSet { updateMusic() } }
    var calm = false { didSet { game.calm = calm; zoom.calm = calm; race.calm = calm; smash.calm = calm } }
    var showDots = false
    var headBlackout = true
    var lookAhead = 0.08
    var safeRadius = 0.6
    var childOnly = false { didSet { pushConfig() } }
    var wholeShadow = false
    private(set) var safeSpot: SIMD3<Double>?

    @ObservationIgnored let camera = CameraTracker()
    @ObservationIgnored private let feedback = Feedback()
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var phoneWatch = PhoneWatch()
    @ObservationIgnored private var map: WallMap?
    @ObservationIgnored private var emptyRoom: [Float] = []
    @ObservationIgnored private var filters: [String: PointFilter] = [:]
    @ObservationIgnored private var finger: SIMD2<Double>?
    @ObservationIgnored private var samples: [ShadowSample] = []
    @ObservationIgnored private var hold: (hand: SIMD3<Double>, since: Double, count: Double)?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTick = 0.0
    @ObservationIgnored private var lastLog = 0.0
    @ObservationIgnored private var resting = false
    @ObservationIgnored private var demoHand = SIMD2(0.9, 0.9)
    /// Simulator only: a waving arm, to see the game without a camera.
    @ObservationIgnored private let autoplay = ProcessInfo.processInfo.arguments.contains("-autoplay")
    @ObservationIgnored private let log = TrackLog()

    private let targets: [SIMD2<Double>] = [[0.45, 0.3], [1.33, 0.3], [0.55, 0.6], [1.23, 0.6]]

    init() {
        let saved = UserDefaults.standard.integer(forKey: Self.piecesKey)
        let pieces = JigsawGame.Tuning.sizes.contains(saved) ? saved : JigsawGame.Tuning.usualSize
        puzzlePieces = pieces
        jigsaw = JigsawGame(seed: UInt64.random(in: 1...UInt64.max), pieces: pieces)
    }

    func start() async {
        guard link == nil else { return }
        if ProcessInfo.processInfo.arguments.contains("-jigsaw") { mode = .jigsaw }
        if ProcessInfo.processInfo.arguments.contains("-draw") { mode = .draw }
        if ProcessInfo.processInfo.arguments.contains("-snow") { mode = .snow }
        if ProcessInfo.processInfo.arguments.contains("-zoom") { mode = .zoom }
        if ProcessInfo.processInfo.arguments.contains("-race") { mode = .race }
        if ProcessInfo.processInfo.arguments.contains("-smash") { mode = .smash }
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        feedback.start()
        motion.deviceMotionUpdateInterval = 1 / 60
        motion.startDeviceMotionUpdates()
        Task { for _ in 0..<4 { logScenes(); try? await Task.sleep(for: .seconds(2)) } }
        let ticker = Ticker { [weak self] in self?.tick() }
        link = CADisplayLink(target: ticker, selector: #selector(Ticker.fire))
        link?.add(to: .main, forMode: .common)
        do {
            try await camera.start { result in
                DispatchQueue.main.async { PlayModel.shared.receive(result) }
            }
            cameraReady = true
            message = "Aim the phone so the whole picture is in view, with nobody in front of the wall. Then scan."
        } catch {
            message = (error as? CameraTracker.Failure)?.rawValue ?? error.localizedDescription
            if (error as? CameraTracker.Failure) == .noLiDAR {
                isDemo = true; phase = .playing; content = .game; updateMusic()
            }
        }
    }

    /// Writes what iOS offers the app, to explain a projector that stays blank.
    private func logScenes() {
        let scenes = UIApplication.shared.connectedScenes.map { s in
            "\(s.session.role.rawValue) state=\(s.activationState.rawValue) size=\((s as? UIWindowScene)?.screen.bounds.size ?? .zero)"
        }
        log.write("scenes: " + scenes.joined(separator: " | "))
    }

    // MARK: Calibration

    func scanWall() async {
        guard cameraReady, phase != .scanning else { return }
        phase = .scanning
        updateMusic()
        map = nil; safeSpot = nil; outside = false
        pushConfig()
        message = "Scanning. Keep everyone out of the way."
        func fail(_ text: String) { phase = .setup; content = .black; message = text; log.write("scan failed: \(text)") }

        content = .black
        try? await Task.sleep(for: .seconds(1))
        // Start after the tap on the button has settled.
        phoneWatch = PhoneWatch(); phoneMoved = false
        let dark = await camera.capture(frames: 6)
        var spots: [SIMD2<Double>] = [], pictures: [[Float]] = []
        for y in [0.12, 0.5, 0.88] {
            for x in [0.12, 0.5, 0.88] {
                let spot = SIMD2(x * Wall.aspect, y)
                content = .dot(spot)
                // Long enough for a projector that shows its picture late.
                try? await Task.sleep(for: .seconds(0.8))
                pictures.append(await camera.capture(frames: 4).luma)
                spots.append(spot)
            }
        }
        content = .black
        try? await Task.sleep(for: .seconds(0.5))
        let empty = await camera.capture(frames: 12)
        // A dot can fall on a pillow or out of view; the rest are enough.
        var seen: [SIMD2<Double>] = [], shown: [SIMD2<Double>] = []
        for (spot, found) in zip(spots, DotFinder.find(pictures, dark: dark.luma, width: Capture.lumaWidth, height: Capture.lumaHeight)) {
            if let found { seen.append(found); shown.append(spot) }
            log.write(String(format: "dot (%.2f,%.2f) ", spot.x, spot.y)
                      + (found.map { String(format: "seen at (%.3f,%.3f)", $0.x, $0.y) } ?? "not seen"))
        }

        guard seen.count >= 6, let rough = Homography.fit(from: seen, to: shown) else {
            return fail("Only \(seen.count) of 9 dots were seen. Check the projector is showing the game, darken the room, and get the whole picture in view.")
        }
        guard let (toWall, used) = Homography.fitIgnoringStrays(from: seen, to: shown, within: 0.04) else {
            return fail("The dots don't line up (error \(Int(min(99, rough.worstError(from: seen, to: shown)) * 100))%). Is something in front of the wall?")
        }
        let error = toWall.worstError(from: used.map { seen[$0] }, to: used.map { shown[$0] })
        for i in seen.indices where !used.contains(i) {
            log.write(String(format: "ignored stray dot (%.2f,%.2f)", shown[i].x, shown[i].y))
        }
        guard let k = empty.intrinsics else { return fail("The camera gave no lens details. Try again.") }

        var points: [SIMD3<Double>] = []
        for y in stride(from: 0, to: empty.depthHeight, by: 2) {
            for x in stride(from: 0, to: empty.depthWidth, by: 2) {
                let z = Double(empty.depth[y * empty.depthWidth + x])
                guard z.isFinite else { continue }
                let image = SIMD2((Double(x) + 0.5) / Double(empty.depthWidth), (Double(y) + 0.5) / Double(empty.depthHeight))
                let w = toWall.apply(image)
                if (0.05...(Wall.aspect - 0.05)).contains(w.x), (0.05...0.8).contains(w.y) {
                    points.append(k.point(at: image, depth: z))
                }
            }
        }
        guard let plane = WallPlane.fit(points) else { return fail("LiDAR could not measure the wall. Move the phone closer.") }
        let found = WallMap(intrinsics: k, plane: plane, toWall: toWall)
        map = found
        emptyRoom = empty.depth
        let left = found.wallPoint(at: k.image(of: .init(0, 0, plane.c)))
        log.write(String(format: "scan ok dots=%d used=%d error=%.4f wall=%.2fm depth=%dx%d", seen.count, used.count, error, simd_length(left), empty.depthWidth, empty.depthHeight))
        if let saved = Self.savedLens {
            map?.setLens(inPicture: saved)
            beginPlaying("Ready. Using the projector position from last time.")
        } else {
            map?.guessLens()
            beginPlaying("Ready. If balloons pop beside his shadow instead of under it, use Fine-tune the aim.")
        }
        if let map {
            let lens = map.lensInPicture
            log.write(String(format: "lens %@ x=%.2f y=%.2f away=%.2f (picture widths, picture is %.2fm wide)",
                             Self.savedLens == nil ? "guessed" : "saved", lens.x, lens.y, lens.z, map.pictureWidth))
        }
    }

    /// Optional: a grown-up covers four dots with a fist's shadow.
    func fineTune() {
        guard map != nil else { return }
        samples = []; hold = nil
        phase = .finding(0)
        pushConfig()
        content = .target(targets[0], progress: 0)
        message = "A grown-up: stand where he plays and cover each red dot with the shadow of your fist. Hold still until the ring fills."
    }

    func cancelFineTune() { beginPlaying("Nothing was changed.") }

    /// Kept relative to the picture, so it still holds after the phone moves.
    private static let lensKey = "shadowplay.lens.v1"
    private static var savedLens: SIMD3<Double>? {
        get { UserDefaults.standard.data(forKey: lensKey).flatMap { try? JSONDecoder().decode(SIMD3<Double>.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: lensKey) }
    }

    private func beginPlaying(_ text: String) {
        pushConfig()
        message = text
        phase = .playing; content = .game; paused = false
        updateMusic()
    }

    private func findProjector(_ result: TrackResult, step: Int) {
        guard let map else { return }
        let target = targets[step]
        // The first guess is rough, so accept any hand whose shadow could be near the target.
        let hand = result.hands
            .filter { map.plane.distance($0.room) > 0.35 }
            .compactMap { h in h.wall.map { (h, simd_distance($0, target)) } }
            .filter { $0.1 < 0.4 }.min { $0.1 < $1.1 }?.0
        guard let hand else { hold = nil; content = .target(target, progress: 0); return }
        if let h = hold, simd_distance(h.hand, hand.room) < 0.07 {
            hold = (h.hand + (hand.room - h.hand) / (h.count + 1), h.since, h.count + 1)
        } else {
            hold = (hand.room, result.time, 1)
        }
        let progress = min(1, (result.time - hold!.since) / 2)
        content = .target(target, progress: progress)
        guard progress >= 1 else { return }

        // The target's place in the room, found by walking the map backwards from its image point.
        samples.append(ShadowSample(hand: hold!.hand, target: map.roomPoint(ofWall: target)))
        hold = nil
        feedback.confirm()
        if step + 1 < targets.count {
            phase = .finding(step + 1)
            content = .target(targets[step + 1], progress: 0)
            return
        }
        let solved = ProjectorFinder.solve(samples)
        let away = solved.map { map.plane.distance($0.position) } ?? 0
        log.write(String(format: "projector away=%.2f error=%.3f", away, solved?.error ?? -1))
        if let solved, solved.error < 0.12, (1...8).contains(away) {
            self.map?.projector = solved.position
            Self.savedLens = self.map?.lensInPicture
            beginPlaying(String(format: "Projector found, %.1f m from the wall (accuracy %.0f cm). It will be remembered.", away, solved.error * 100))
        } else {
            samples = []
            phase = .finding(0)
            content = .target(targets[0], progress: 0)
            message = "Those four didn't agree. Try again: cover each dot fully with your fist's shadow, arm out to the side, and hold still."
        }
    }

    // MARK: Playing

    func setSafeSpot() {
        safeSpot = latest.player
        message = safeSpot == nil ? "Nobody is being tracked, so the safe spot isn't set." : "Safe spot set. The game pauses if he leaves it."
    }
    func clearSafeSpot() { safeSpot = nil; outside = false }
    func togglePause() { paused.toggle(); updateMusic() }
    private func updateMusic() { feedback.setMusic(music && phase == .playing && !paused) }
    func touchWall(_ p: SIMD2<Double>?) {
        finger = p
        if p == nil { drawing.lift("finger") }
    }
    func clearDrawing() { drawing.clear(); feedback.wipe() }

    private func pushConfig() {
        camera.set(TrackConfig(map: map, emptyRoom: emptyRoom, childOnly: childOnly && phase == .playing))
    }

    /// Draws less often while nobody is there.
    private func rest(_ on: Bool) {
        guard on != resting else { return }
        resting = on
        link?.preferredFrameRateRange = on ? CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30) : .default
        log.write(on ? "nobody here, resting" : "somebody is back")
    }

    private func receive(_ result: TrackResult) {
        rest(result.resting)
        let gap = result.time - latest.time
        if gap > 0 { fps += (1 / gap - fps) * 0.1 }
        if let p = result.tip { tip.add(p, time: result.time) }
        if mode == .draw || mode == .smash {
            let s = result.silhouette
            // Skip specks: the top must have shadow around it.
            if let p = s.sorted(by: { $0.y < $1.y }).first(where: { p in s.count { simd_distance($0, p) < 0.08 } >= 4 }) {
                top.add(p, time: result.time)
            }
        }
        guard result.hasBodies else {
            latest.time = result.time
            latest.silhouette = result.silhouette
            latest.arms = result.arms
            return
        }
        latest = result
        for h in result.heads {
            let near = patches.indices.min { simd_distance(patches[$0].wall, h.wall) < simd_distance(patches[$1].wall, h.wall) }
            if let i = near, simd_distance(patches[i].wall, h.wall) < 0.4 {
                patches[i].wall += (h.wall - patches[i].wall) * 0.4
                patches[i].radius += (h.radius - patches[i].radius) * 0.15
                patches[i].lastSeen = result.time
            } else {
                patches.append(FacePatch(wall: h.wall, radius: h.radius, lastSeen: result.time))
            }
        }
        for h in result.hands { if let w = h.wall { filters[h.id, default: PointFilter()].add(w, time: result.time) } }
        if phase == .playing { for h in result.hands { if let w = h.wall { reach.add(w) } } }
        if case .finding(let step) = phase { findProjector(result, step: step) }

        if let safeSpot, let p = result.player {
            let away = hypot(p.x - safeSpot.x, p.z - safeSpot.z)
            // Come back a little further in before restarting, so it doesn't flicker.
            let now = away > (outside ? safeRadius * 0.85 : safeRadius)
            if now != outside { outside = now }
        }
        if phase == .playing, result.time - lastLog > 1 {
            lastLog = result.time
            let hands = result.hands.map { h in
                String(format: "%@ conf=%.2f wall=(%.2f,%.2f) off=%.2fm", h.id, h.confidence, h.wall?.x ?? -9, h.wall?.y ?? -9,
                       map?.plane.distance(h.room) ?? -1)
            }
            let torsos = result.torsos.map { String(format: "%.2f", $0) }.joined(separator: "/")
            log.write(String(format: "battery=%.0f%@ fps=%.0f delay=%.0fms wait=%.0fms skipped=%d popped=%d heat=%d faces=%d shadow=%d arms=%d tilt=%.1f turn=%.1f torso=%@ ", Double(UIDevice.current.batteryLevel) * 100,
                             UIDevice.current.batteryState == .unplugged ? "" : "+", fps, result.delay * 1000, result.age * 1000, result.skipped,
                             game.popped, ProcessInfo.processInfo.thermalState.rawValue,
                             result.heads.count, result.silhouette.count, result.arms.count, phoneWatch.tilted, phoneWatch.turned, torsos) + hands.joined(separator: " | "))
        }
    }

    private func watchPhone() {
        guard let m = motion.deviceMotion else { return }
        phoneWatch.add(down: [m.gravity.x, m.gravity.y, m.gravity.z],
                       rate: [m.rotationRate.x, m.rotationRate.y, m.rotationRate.z], time: m.timestamp)
        if phoneWatch.moved, !phoneMoved, phase == .playing {
            phoneMoved = true
            log.write(String(format: "phone moved %.1f degrees since the scan", phoneWatch.degrees))
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, now - lastTick)
        lastTick = now; clock = now
        watchPhone()
        // Fade in fast, hold through brief misses, then fade out slowly, so it never flickers.
        for i in patches.indices {
            let seen = now - patches[i].lastSeen < 0.6
            patches[i].opacity = min(1, max(0, patches[i].opacity + (seen ? dt / 0.12 : -dt / 0.5)))
        }
        patches.removeAll { $0.opacity == 0 && now - $0.lastSeen > 0.6 }
        guard phase == .playing else { return }
        handDots = filters.compactMapValues { $0.predicted(at: now, lead: lookAhead) }
        bursts.removeAll { now - $0.start > 0.6 }
        guard !paused, !outside else { return }
        barLevel += (game.progress - barLevel) * (1 - exp(-dt * 5))
        let (progress, party) = switch mode {
        case .pop: (game.progress, game.partyLeft > 0)
        case .jigsaw: (Double(jigsaw.placed.count) / Double(jigsaw.board.count), jigsaw.celebrating > 0)
        case .draw, .snow: (0.3, false)
        case .race: (0.5, false)
        case .smash: (smash.progress, smash.partyLeft > 0)
        case .zoom: (zoom.progress, zoom.rushLeft > 0)
        }
        partyGlow += ((party ? 1 : 0) - partyGlow) * (1 - exp(-dt * 2.5))
        feedback.setMood(progress: progress, party: party)
        feedback.playCarols(dt)
        moveTruck(dt)
        pieceDrop = game.partyLeft > 0 ? min(1, pieceDrop + dt / 1.1) : 0
        if mode == .draw { playDrawing(dt); return }
        if mode == .snow { playSnow(dt); return }
        if mode == .zoom { playZoom(dt); return }
        if mode == .race { playRace(dt); return }
        if mode == .smash { playSmash(dt); return }
        var touches = Array(handDots.values)
        var shadow = now - latest.time < 0.3 ? latest.silhouette : []
        if autoplay, isDemo {
            let a = -0.6 + 0.9 * sin(now * 1.3), base = SIMD2(0.9 + 0.35 * sin(now * 0.4), 0.95)
            shadow = (0..<22).flatMap { i in (-1...1).map { base + SIMD2(sin(a), -cos(a)) * Double(i) * 0.028 + SIMD2(Double($0) * 0.028, 0) } }
            demoShadow = shadow
        }
        let arms = now - latest.time < 0.3 ? latest.arms : []
        let popping = wholeShadow || (autoplay && isDemo) ? shadow : arms
        touches += popping
        if mode == .jigsaw { playJigsaw(dt, shadow: popping, body: shadow); return }
        if let finger { touches.append(finger) }
        for event in game.step(dt, touches: touches, shadow: shadow) {
            switch event {
            case .popped(let f), .vehiclePopped(_, let f): bursts.append(Burst(pop: f, start: now))
            default: break
            }
            feedback.play(event, at: now)
        }
    }

    private func playSnow(_ dt: Double) {
        var shadow = clock - latest.time < 0.3 ? latest.silhouette : []
        shadow += handDots.values
        if let finger { shadow.append(finger) }
        if autoplay, isDemo {
            let base = SIMD2(0.89 + 0.8 * sin(clock * 0.9), 1.0), a = 0.5 * sin(clock * 1.7)
            demoShadow = (0..<18).map { base + SIMD2(sin(a), -cos(a)) * Double($0) * 0.03 }
            shadow += demoShadow
        }
        for event in snow.step(dt, shadow: shadow) {
            feedback.play(event, at: clock)
            if event != .swept { log.write("snow \(event) picture=\(snow.picture) finished=\(snow.finished)") }
        }
    }

    private func playZoom(_ dt: Double) {
        // Any part of his shadow counts: it is seen far more often than hands.
        var shadow = clock - latest.time < 0.3 ? latest.silhouette : []
        shadow += handDots.values
        if let finger { shadow.append(finger) }
        if autoplay, isDemo {
            let base = SIMD2(0.89 + 0.6 * sin(clock * 0.7), 1.0), a = 0.6 * sin(clock * 1.7)
            demoShadow = (0..<18).map { base + SIMD2(sin(a), -cos(a)) * Double($0) * 0.03 }
            shadow += demoShadow
        }
        for event in zoom.step(dt, shadow: shadow) {
            feedback.play(event, at: clock)
            if event != .whizzed { log.write(String(format: "zoom %@ leaps=%d pace=%.2f", "\(event)", zoom.leaps, zoom.pace)) }
        }
    }

    /// Every race begins somewhere else.
    private func newRace() {
        let last = race.place(at: 0)
        repeat { race = RaceGame(seed: UInt64.random(in: 1...UInt64.max)) } while race.place(at: 0) == last
        race.calm = calm
    }

    private func playRace(_ dt: Double) {
        // The middle of his whole shadow steers, so stepping sideways or reaching out both work.
        let shadow = clock - latest.time < 0.5 ? latest.silhouette : []
        // A few stray points are noise, not a child.
        var target = shadow.count >= 20 ? shadow.reduce(0) { $0 + $1.x } / Double(shadow.count) : nil
        // Shadow past the picture's edge isn't seen, which pulls the middle inwards. Steering a little further makes up for it.
        target = target.map { Wall.aspect / 2 + ($0 - Wall.aspect / 2) * 1.25 }
        if let finger { target = finger.x }
        if autoplay, isDemo {
            // Follows the road, but wanders off it now and then.
            let off = clock.truncatingRemainder(dividingBy: 14) > 12 ? 0.6 : 0
            let x = Wall.aspect / 2 + race.road(at: race.distance + 0.5) + off
            target = x
            demoShadow = (0..<9).map { SIMD2(x, 1 - Double($0) * 0.03) }
        }
        for event in race.step(dt, target: target) {
            feedback.play(event)
            log.write(String(format: "race %@ distance=%.0f crashes=%d jumps=%d gates=%d", "\(event)", race.distance, race.crashes, race.jumps, race.gates))
        }
    }

    private func playSmash(_ dt: Double) {
        let shadow = clock - latest.time < 0.3 ? latest.silhouette : []
        // The hand that already has the hammer keeps it. Hands hanging below the picture can still hold it up into view.
        let hands = handDots.values.filter { (-0.1...(Wall.aspect + 0.1)).contains($0.x) && (0...1.15).contains($0.y) }
        var hand = smash.hand.map { held in hands.min { simd_distance($0, held) < simd_distance($1, held) } } ?? hands.min { $0.y < $1.y }
        hand = hand ?? tip.predicted(at: clock, lead: lookAhead) ?? top.predicted(at: clock, lead: 0)
        if let finger { hand = finger }
        if autoplay, isDemo {
            let goal = SIMD2(SmashGame.Tuning.places[Int(clock / 3) % 3] + 0.05 * sin(clock * 2), 0.88)
            demoHand += (goal - demoHand) * (1 - exp(-dt * 4))
            hand = demoHand
            demoShadow = (0..<6).map { demoHand + SIMD2(0.008, 0.028) * Double($0) }
        }
        var lean = 0.0
        if let hand, !shadow.isEmpty { lean = (hand.x - shadow.reduce(0) { $0 + $1.x } / Double(shadow.count)) * 5 }
        for event in smash.step(dt, hand: hand, lean: lean) {
            feedback.play(event)
            log.write("smash \(event) smashed=\(smash.smashed)")
        }
    }

    private func playDrawing(_ dt: Double) {
        var hands = handDots
        // Hands hanging below the picture don't count as painting.
        if !hands.values.contains(where: { (0...Wall.aspect).contains($0.x) && (0...1).contains($0.y) }) {
            if let p = tip.predicted(at: clock, lead: lookAhead) { hands["tip"] = p }
            else if let p = top.predicted(at: clock, lead: 0) { hands["top"] = p }
        }
        if let finger { hands["finger"] = finger }
        if autoplay, isDemo {
            // Paint a wavy loop, and fetch a new colour every six seconds.
            let turn = Int(clock / 6), fetching = clock.truncatingRemainder(dividingBy: 6) < 1.6
            let goal = fetching ? DrawGame.pots[turn % DrawGame.pots.count]
                : SIMD2(0.89 + 0.5 * cos(clock * 1.1), 0.5 + 0.3 * sin(clock * 2.3 + Double(turn)))
            demoHand += (goal - demoHand) * (1 - exp(-dt * 5))
            hands["demo"] = demoHand
            demoShadow = (0..<14).map { demoHand + SIMD2(0.012, 0.028) * Double($0) }
        }
        for event in drawing.step(dt, hands: hands, shadow: clock - latest.time < 0.3 ? latest.silhouette : []) {
            feedback.play(event)
            log.write("draw \(event)")
        }
    }

    private func playJigsaw(_ dt: Double, shadow: [SIMD2<Double>], body: [SIMD2<Double>]) {
        var hands = handDots
        if let finger { hands["finger"] = finger }
        if autoplay, isDemo, let loose = jigsaw.loose {
            let goal = jigsaw.holder == nil ? jigsaw.position : jigsaw.board.home(loose) + SIMD2(0, jigsaw.board.piece.y * 0.3)
            demoHand += (goal - demoHand) * (1 - exp(-dt * 1.2))
            hands["demo"] = demoHand
            demoShadow = (0..<14).map { demoHand + SIMD2(0.012, 0.028) * Double($0) }
        }
        for event in jigsaw.step(dt, hands: hands, shadow: shadow, body: body, reachTop: reach.top) {
            feedback.play(event)
            if event == .finished { truck = -0.35; truckIsFire = jigsaw.finished % 2 == 1; if truckIsFire { feedback.siren() } else { feedback.truckHorn() } }
            log.write(String(format: "jigsaw %@ placed=%d/%d finished=%d reach=%.2f", "\(event)", jigsaw.placed.count,
                             jigsaw.board.count, jigsaw.finished, reach.top))
        }
    }

    private func moveTruck(_ dt: Double) {
        if let x = truck {
            truck = x > Wall.aspect + 0.35 ? nil : x + dt * (truckIsFire ? 0.34 : 0.16)
        }
    }
}

private final class Ticker: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}

/// Numbers only, never pictures. Kept in Documents so the Mac can copy it off.
private final class TrackLog {
    private let file: FileHandle?
    init() {
        let url = URL.documentsDirectory.appending(path: "tracking.log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        file = try? FileHandle(forWritingTo: url)
    }
    func write(_ line: String) {
        try? file?.write(contentsOf: Data("\(Date.now.formatted(.iso8601)) \(line)\n".utf8))
    }
}
