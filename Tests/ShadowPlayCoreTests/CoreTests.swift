import simd
import Testing
@testable import ShadowPlayCore

/// A made-up room: phone at the origin, wall about 3.3 m away and slightly turned,
/// projector 0.6 m to the right and 0.2 m below the phone.
struct Room {
    let k = Intrinsics(fx: 0.68, fy: 0.9, cx: 0.5, cy: 0.5)
    let plane = WallPlane(a: 0.12, b: -0.05, c: 3.3)
    let projector = SIMD3(0.6, 0.2, 0.05)

    /// 3D place of a wall-unit point; the picture is 2.4 m wide.
    func onWall(_ w: SIMD2<Double>) -> SIMD3<Double> {
        let x = -1.1 + w.x * 1.35, y = -0.8 + w.y * 1.35
        return [x, y, plane.a * x + plane.b * y + plane.c]
    }
    var map: WallMap {
        let grid = [0.1, 0.9, 1.7].flatMap { x in [0.1, 0.5, 0.9].map { SIMD2(x, $0) } }
        return WallMap(intrinsics: k, plane: plane,
                       toWall: Homography.fit(from: grid.map { k.image(of: onWall($0)) }, to: grid)!)
    }
    /// A hand part of the way from the wall to the projector.
    func hand(covering w: SIMD2<Double>, along: Double) -> SIMD3<Double> {
        let t = onWall(w)
        return t + (projector - t) * along
    }
}

@Test func planeIgnoresPillows() throws {
    let room = Room()
    var points: [SIMD3<Double>] = []
    for x in stride(from: 0.0, to: 1.7, by: 0.05) {
        for y in stride(from: 0.0, to: 1.0, by: 0.05) {
            var p = room.onWall([x, y])
            if y > 0.8 { p.z -= 0.25 }
            points.append(p)
        }
    }
    let fit = try #require(WallPlane.fit(points))
    #expect(abs(fit.distance(room.onWall([0.8, 0.4]))) < 0.01)
}

@Test func projectorIsFoundFromShadows() throws {
    let room = Room()
    let map = room.map
    let targets: [SIMD2<Double>] = [[0.4, 0.3], [1.4, 0.3], [0.5, 0.7], [1.3, 0.7]]
    let samples = targets.enumerated().map { i, t in
        ShadowSample(hand: room.hand(covering: t, along: 0.35 + Double(i) * 0.05),
                     target: map.wallPoint(at: room.k.image(of: room.onWall(t))))
    }
    let found = try #require(ProjectorFinder.solve(samples))
    #expect(simd_distance(found.position, room.projector) < 0.001)
    #expect(found.error < 0.001)
}

@Test func shadowLandsWhereTheProjectorThrowsIt() throws {
    let room = Room()
    var map = room.map
    map.projector = room.projector
    for along in [0.02, 0.3, 0.5] {
        let s = try #require(map.shadow(of: room.hand(covering: [1.2, 0.4], along: along)))
        #expect(simd_distance(s, [1.2, 0.4]) < 0.001)
    }
    #expect(map.shadow(of: room.projector) == nil)
}

@Test func filterFollowsAndForgets() throws {
    var f = PointFilter()
    for i in 0...30 { f.add([Double(i) / 30, 0.5], time: Double(i) / 30) }
    let p = try #require(f.predicted(at: 1, lead: 0.05))
    #expect(abs(p.x - 1) < 0.06)
    #expect(f.predicted(at: 1.5, lead: 0) == nil)
}

@Test func lensSurvivesTheRoundTrip() {
    var map = Room().map
    map.projector = Room().projector
    let lens = map.lensInPicture
    #expect(lens.z > 0)
    map.projector = .zero
    map.setLens(inPicture: lens)
    #expect(simd_distance(map.projector, Room().projector) < 0.001)
}

@Test func guessedLensIsCentredAndLevelWithThePhone() {
    var map = Room().map
    map.guessLens()
    #expect(abs(map.lensInPicture.x - 0.5) < 0.001)
    #expect(abs(map.plane.distance(map.projector) - WallMap.throwRatio * map.pictureWidth) < 0.001)
    #expect(abs(map.projector.y) < 0.25)
}

@Test func newBalloonsKeepClearOfHisShadow() {
    for seed in 1...50 {
        var g = BalloonGame(seed: UInt64(seed))
        _ = g.step(1 / 60, touches: [], shadow: [[0.3, 0.5], [0.4, 0.8]])
        #expect(g.floaters[0].position.x > 0.55)
    }
}

/// Plays by always touching the lowest visible thing.
func play(_ g: inout BalloonGame, seconds: Double) -> [GameEvent] {
    var all: [GameEvent] = []
    for _ in 0..<Int(seconds * 60) {
        let target = g.floaters.filter { $0.position.y < 0.95 }.max { $0.position.y < $1.position.y }
        all += g.step(1 / 60, touches: target.map { [$0.position] } ?? [])
    }
    return all
}

@Test func playingFillsTheBarAndStartsAParty() {
    var g = BalloonGame(seed: 7)
    let events = play(&g, seconds: 60)
    #expect(events.contains(.party))
    #expect(g.parties >= 1)
    #expect(events.contains { if case .hit(let f) = $0 { f.kind == .giant } else { false } })
    #expect((0...1).contains(g.progress))
    #expect((1...4).contains(g.puzzlePieces))
}

@Test func calmHasNoSurprises() {
    var g = BalloonGame(seed: 7)
    g.calm = true
    for e in play(&g, seconds: 60) {
        if case .popped(let f) = e { #expect(f.kind == .balloon || f.kind == .bubble) }
    }
    #expect(g.parties == 0)
}

@Test func sameSeedSameGameAndNeverCrowded() {
    var a = BalloonGame(seed: 3), b = BalloonGame(seed: 3)
    for _ in 0..<6000 {
        _ = a.step(1 / 60, touches: []); _ = b.step(1 / 60, touches: [])
        #expect(a.floaters.count <= BalloonGame.Tuning.maxFloaters)
    }
    #expect(a.floaters == b.floaters)
    #expect(a.popped == 0)
}

@Test func toysBounceOffHisShadowAndStayInThePicture() {
    var g = BalloonGame(seed: 11)
    // A flat arm across the whole picture.
    let arm = stride(from: 0.0, through: Wall.aspect, by: 0.03).map { SIMD2($0, 0.7) }
    var bounced = false
    for _ in 0..<3600 {
        let high = g.floaters.first { $0.position.y < 0.5 }
        if g.step(1 / 60, touches: high.map { [$0.position] } ?? [], shadow: arm).contains(.bounced) { bounced = true }
        for t in g.toys {
            #expect((0...Wall.aspect).contains(t.position.x) && t.position.y <= 1)
        }
    }
    #expect(bounced)
}

@Test func carryingEveryPieceFinishesThePuzzle() {
    var g = JigsawGame(seed: 5)
    var events: [JigsawEvent] = []
    var hand = SIMD2(0.9, 0.9)
    for _ in 0..<(60 * 60) where g.finished == 0 {
        let to = g.holder == nil ? g.position : g.board.home(g.loose!) + SIMD2(0, g.board.piece.y * 0.3)
        hand += (to - hand) * 0.05
        events += g.step(1 / 60, hands: ["L": hand])
    }
    #expect(g.finished == 1)
    #expect(events.filter { $0 == .placed }.count == JigsawGame.Tuning.usualSize)
    for _ in 0..<500 { events += g.step(1 / 60, hands: [:]) }
    #expect(events.last == .started && g.picture == 0 && g.placed.isEmpty)
}

@Test func touchingWithoutATrackedHandStillWorks() {
    var g = JigsawGame(seed: 5)
    for _ in 0..<(60 * 60) where g.finished == 0 { _ = g.step(1 / 60, hands: [:], shadow: [g.position]) }
    #expect(g.finished == 1)
}

@Test func pieceStaysPutWhenTheHandIsLost() {
    var g = JigsawGame(seed: 5)
    for _ in 0..<60 { _ = g.step(1 / 60, hands: ["L": g.position]) }
    #expect(g.holder == "L")
    let before = g.position
    for _ in 0..<30 { _ = g.step(1 / 60, hands: [:]) }
    #expect(g.holder == "L" && g.position == before)
    for _ in 0..<60 { _ = g.step(1 / 60, hands: [:]) }
    #expect(g.holder == nil && g.position == before)
}

@Test func bodyShadowOnlyHelpsAPieceAHandHasHad() {
    var g = JigsawGame(seed: 5)
    let start = g.position
    for _ in 0..<120 { _ = g.step(1 / 60, hands: [:], body: [g.position]) }
    #expect(g.position == start && g.placed.isEmpty)
    _ = g.step(1 / 60, hands: ["L": g.position])
    for _ in 0..<180 where g.placed.isEmpty { _ = g.step(1 / 60, hands: [:], body: [g.position]) }
    #expect(g.placed.count == 1)
}

@Test func aNudgedPhoneIsNoticedButATapIsNot() {
    func watch(_ rate: (Double) -> SIMD3<Double>, down: (Double) -> SIMD3<Double> = { _ in [-1, 0, 0] }) -> PhoneWatch {
        var w = PhoneWatch()
        for i in 1...600 { let t = Double(i) / 60; w.add(down: down(t), rate: rate(t), time: t) }
        return w
    }
    #expect(!watch { _ in [0.01, 0.01, 0] }.moved, "sensor drift")
    #expect(!watch { t in t < 0.5 ? [0.3 * sin(t * 4 * .pi), 0, 0] : .zero }.moved, "a tap that settles back")
    #expect(watch { t in t < 0.5 ? [0.1, 0, 0] : .zero }.moved, "turned sideways")
    #expect(watch({ _ in .zero }, down: { t in t < 1 ? [-1, 0, 0] : [-1, 0, 0.04] }).moved, "tilted")
}

@Test func holdingAPotPicksItsColourAndPassingDoesNot() {
    var g = DrawGame()
    for _ in 0..<6 { #expect(g.step(1 / 60, hands: ["L": DrawGame.pots[3]]).isEmpty) }
    #expect(g.colour == 0)
    var events: [DrawEvent] = []
    for _ in 0..<60 { events += g.step(1 / 60, hands: ["L": DrawGame.pots[3]]) }
    #expect(events == [.picked(3)] && g.strokes.isEmpty)
    _ = g.step(1 / 60, hands: ["L": [0.9, 0.5]])
    #expect(g.strokes.map(\.colour) == [3])
}

@Test func linesSurviveShortGapsAndBreakOnJumps() {
    var g = DrawGame()
    for i in 0..<20 { _ = g.step(1 / 60, hands: ["L": [0.6 + Double(i) * 0.01, 0.5]]) }
    for _ in 0..<20 { _ = g.step(1 / 60, hands: [:]) }
    _ = g.step(1 / 60, hands: ["R": [0.85, 0.5]])
    #expect(g.strokes.count == 1, "the same line, though the hand changed name")
    _ = g.step(1 / 60, hands: ["R": [1.4, 0.5]])
    #expect(g.strokes.count == 2)
    g.clear()
    #expect(g.strokes.isEmpty)
}

@Test func theRainbowPotPaintsEveryColourWithRedOutside() throws {
    for direction in [1.0, -1.0] {
        var g = DrawGame()
        for _ in 0..<30 { _ = g.step(1 / 60, hands: ["L": DrawGame.pots[DrawGame.Tuning.rainbow]]) }
        #expect(g.colour == DrawGame.Tuning.rainbow)
        // An arc over the middle, drawn either way, long enough to be split.
        for i in 0...400 {
            let a = Double.pi * Double(i) / 400
            _ = g.step(1 / 60, hands: ["L": [0.89 - direction * 0.55 * cos(a), 0.85 - 0.6 * sin(a)]])
        }
        #expect(g.strokes.count >= 1)
        for s in g.strokes {
            #expect(s.bands.count == 6)
            let middle = s.points.count / 2
            let far = s.bands.map { simd_distance($0[middle], [0.89, 0.85]) }
            #expect(far == far.sorted(by: >), "red outside, purple inside")
        }
    }
}

@Test func anyShadowPicksAColourOncePerTouch() {
    var g = DrawGame()
    func blob(_ p: SIMD2<Double>) -> [SIMD2<Double>] { [p, p + [0.02, 0], p + [0, 0.02]] }
    var events: [DrawEvent] = []
    for _ in 0..<60 { events += g.step(1 / 60, hands: [:], shadow: blob(DrawGame.pots[4])) }
    // Covering two pots at once must not flick between them.
    for _ in 0..<120 { events += g.step(1 / 60, hands: [:], shadow: blob(DrawGame.pots[4]) + blob(DrawGame.pots[5])) }
    #expect(events == [.picked(4), .picked(5)])
    // A hand wins even where his body already is.
    events = []
    for _ in 0..<30 { events += g.step(1 / 60, hands: ["L": DrawGame.pots[4]], shadow: blob(DrawGame.pots[4])) }
    #expect(events == [.picked(4)])
    for _ in 0..<60 { _ = g.step(1 / 60, hands: [:], shadow: blob(DrawGame.pots[6])) }
    #expect(g.colour == DrawGame.Tuning.rainbow, "the rainbow needs no tracked hand")
}

@Test func reachingTowardsASideMeansTheNearestPot() {
    let meant: [(SIMD2<Double>, Int?)] = [([-0.05, 0.93], 6), ([-0.05, 0.80], 2), ([-0.01, 0.60], 1), ([-0.21, 1.09], 6),
                                          ([0.10, 0.46], 0), ([1.95, 0.5], 3), ([0.9, 0.6], nil), ([0.1, 0.3], nil)]
    for (p, pot) in meant { #expect(DrawGame.pot(at: p) == pot, "\(p)") }
}

@Test func holdingTheWipeButtonClearsButBrushingPastDoesNot() {
    var g = DrawGame()
    for i in 0..<20 { _ = g.step(1 / 60, hands: ["L": [0.6 + Double(i) * 0.01, 0.5]]) }
    let w = DrawGame.wipe, shadow = [w, w + [0.02, 0], w + [0, 0.02]]
    for _ in 0..<30 { #expect(g.step(1 / 60, hands: [:], shadow: shadow).isEmpty) }
    #expect(g.wiping > 0.2)
    for _ in 0..<60 { _ = g.step(1 / 60, hands: [:]) }
    #expect(g.wiping == 0 && !g.strokes.isEmpty)
    var events: [DrawEvent] = []
    for _ in 0..<300 { events += g.step(1 / 60, hands: [:], shadow: shadow) }
    #expect(events == [.wiped] && g.strokes.isEmpty)
}

@Test func sweepingLowSnowRevealsThePictureThenItSnowsAgain() {
    var g = SnowGame(seed: 4)
    #expect(g.step(1 / 60, shadow: []).isEmpty && g.progress == 0)
    var events: [SnowEvent] = []
    // He never gets higher than the middle.
    for i in 0..<20000 where g.celebrating == 0 {
        let t = Double(i) / 60
        let before = g.progress
        events += g.step(1 / 60, shadow: [[0.89 + 0.85 * sin(t * 0.9), 0.75 + 0.23 * sin(t * 7)]])
        #expect(g.progress >= before)
    }
    #expect(events.last == .revealed && g.finished == 1 && g.picture == 0)
    events = []
    for _ in 0..<840 { events += g.step(1 / 60, shadow: []) }
    #expect(events.filter { $0 != .dropped } == [.snowed] && g.picture == 1 && g.covered.allSatisfy { $0 } && g.snowOpacity == 1)
}

@Test func theSnowPictureIsMixedUpEveryRound() {
    var g = SnowGame(seed: 4), places: Set<Int> = [], ways: Set<Bool> = [], last = -1
    let everywhere = stride(from: 0.0, through: Wall.aspect, by: 0.03).flatMap { x in stride(from: 0.0, through: 1, by: 0.03).map { SIMD2(x, $0) } }
    for _ in 0..<12 {
        let place = g.order.firstIndex(of: .truck)!
        #expect(place != last)
        last = place; places.insert(place); ways.insert(g.facesLeft)
        #expect(g.x(of: g.order[0]) > 0.1 && g.x(of: g.order[2]) < Wall.aspect - 0.1)
        #expect(g.x(of: g.order[0]) < g.x(of: g.order[1]) && g.x(of: g.order[1]) < g.x(of: g.order[2]))
        _ = g.step(1 / 60, shadow: everywhere)
        for _ in 0..<840 { _ = g.step(1 / 60, shadow: []) }
    }
    #expect(places.count == 3 && ways.count == 2)
}

@Test func everyCarolFillsWholeBarsAndPlaysInTurn() {
    for s in Carols.songs {
        let bars = (s.beats - s.pickup) / Double(s.beatsInBar)
        #expect(abs(bars - bars.rounded()) < 0.001, "\(s.name) has \(bars) bars")
        #expect(s.tune.allSatisfy { (-5...17).contains($0.0) })
    }
    var c = Carols(), heard = 0, order = [0]
    for _ in 0..<(60 * 240) {
        let notes = c.advance(1 / 60)
        heard += notes.count { $0.part == .tune }
        #expect(notes.allSatisfy { $0.delay >= 0 && $0.delay < 1.0 / 60 })
        if c.current != order.last { order.append(c.current) }
        if order.count == 5 { break }
    }
    #expect(order == [0, 1, 2, 3, 0])
    #expect(heard == Carols.songs.reduce(0) { $0 + $1.tune.count }, "every note once")
}

@Test func touchingAnUncoveredGiftLetsACarOut() throws {
    var g = SnowGame(seed: 4)
    let spot = g.gifts[0].centre
    // Under the snow a touch only sweeps; it opens a moment after he can see it.
    var events = g.step(1 / 60, shadow: [spot])
    #expect(!events.contains(.opened))
    let around = [SIMD2(0, 0), SIMD2(0.05, 0), SIMD2(-0.05, 0), SIMD2(0, 0.05), SIMD2(0, -0.05)].map { spot + $0 }
    for _ in 0..<90 { events += g.step(1 / 60, shadow: around) }
    #expect(events.count { $0 == .opened } == 1, "once only")
    for _ in 0..<60 { _ = g.step(1 / 60, shadow: around) }
    let car = try #require(g.gifts[0].car), before = g.gifts[0].x
    #expect(abs(car.x - before) > 0.15)
    for _ in 0..<300 { _ = g.step(1 / 60, shadow: []) }
    let later = try #require(g.gifts[0].car)
    #expect(!(0...Wall.aspect).contains(later.x), "it has driven off")
    #expect(g.gifts[1].opened == nil && g.gifts[0].toy != g.gifts[1].toy)
}

@Test func trackingRestsOnlyWhenNobodyIsThere() {
    var p = Presence(), t = 0.0
    func run(_ seconds: Double, _ shadow: (Double) -> Int, bodies: Int = 0) { for _ in 0..<Int(seconds * 5) { t += 0.2; p.add(shadow: shadow(t), bodies: bodies, time: t) } }
    run(30, { _ in 20 }, bodies: 1)
    #expect(!p.resting, "standing still but recognised")
    run(30) { 20 + Int(12 * sin($0)) }
    #expect(!p.resting, "moving but not recognised")
    run(15) { _ in 65 }
    #expect(p.resting, "a cushion left in view")
    run(0.2) { _ in 75 }
    #expect(!p.resting, "wakes at the first look")
}

@Test func potsDoNotOverlap() {
    for (i, a) in DrawGame.pots.enumerated() {
        for b in DrawGame.pots[(i + 1)...] { #expect(simd_distance(a, b) >= 0.139) }
    }
}

@Test func paintNeverPilesUpForever() {
    var g = DrawGame()
    for i in 0..<20000 { let a = Double(i) * 0.1; _ = g.step(1 / 60, hands: ["L": [0.89 + 0.3 * cos(a), 0.4 + 0.3 * sin(a)]]) }
    #expect(g.strokes.reduce(0) { $0 + $1.points.count } <= DrawGame.Tuning.maxPoints + DrawGame.Tuning.strokePoints)
}

@Test func everythingIsWithinReach() {
    for top in [0.40, 0.58, 0.62] {
        for pieces in JigsawGame.Tuning.sizes {
            let b = JigsawGame.board(top: top, pieces: pieces)
            #expect(b.count == pieces && b.origin.y > 0.3 && b.origin.y + b.size.y <= 0.97)
            // A hand no higher than his reach gets a top-row piece close enough to snap.
            #expect(top - b.piece.y * 0.3 - b.home(0).y <= JigsawGame.Tuning.snap + 0.001)
            // Room for a whole loose piece at the side.
            #expect(b.origin.x - 0.06 - b.piece.x >= -0.001)
        }
    }
}

@Test func everySizeCanBeFinishedWithoutReachingHigher() {
    for pieces in JigsawGame.Tuning.sizes {
        var g = JigsawGame(seed: 5, pieces: pieces)
        var hand = SIMD2(0.9, 0.9)
        for _ in 0..<(60 * 120) where g.finished == 0 {
            var to = g.holder == nil ? g.position : g.board.home(g.loose!) + SIMD2(0, g.board.piece.y * 0.3)
            to.y = max(to.y, Reach.usual + 0.01)
            hand += (to - hand) * 0.05
            _ = g.step(1 / 60, hands: ["L": hand])
        }
        #expect(g.finished == 1, "\(pieces) pieces")
    }
}

@Test func resizingStartsAFreshPuzzle() {
    var g = JigsawGame(seed: 5, pieces: 4)
    for _ in 0..<600 where g.placed.isEmpty { _ = g.step(1 / 60, hands: [:], shadow: [g.position]) }
    g.resize(to: 9)
    #expect(g.placed.isEmpty && g.board.count == 9 && g.loose != nil)
}

@Test func reachIsLearnedFromHisHands() {
    var r = Reach()
    #expect(r.top == Reach.usual)
    for i in 0..<600 { r.add([0.9, 0.45 + 0.5 * Double(i % 100) / 100]) }
    #expect(abs(r.top - 0.5) < 0.02)
    r.add([0.9, -0.5]); r.add([0.9, 1.4])
    #expect(abs(r.top - 0.5) < 0.02)
}

@Test func fourTouchesPopTheFireTruck() {
    var g = BalloonGame(seed: 2)
    var hits = 0, popped = false
    for _ in 0..<(60 * 30) where !popped {
        let truck = g.vehicles.first { $0.kind == .fireTruck }
        for e in g.step(1 / 60, touches: truck.map { [$0.centre] } ?? []) {
            if e == .vehicleHit(.fireTruck) { hits += 1 }
            if case .vehiclePopped(.fireTruck, _) = e { popped = true }
        }
    }
    #expect(popped && hits == 3 && g.toys.count >= 5)
}

@Test func theRoadIsBusyAndShowsEveryVehicle() {
    var g = BalloonGame(seed: 2)
    var seen: Set<VehicleKind> = [], most = 0, empty = 0
    for _ in 0..<(60 * 90) {
        for e in g.step(1 / 60, touches: g.vehicles.first.map { [$0.centre] } ?? []) {
            if case .vehicleComing(let k) = e { seen.insert(k) }
        }
        most = max(most, g.vehicles.count)
        if g.vehicles.isEmpty { empty += 1 }
        #expect(g.vehicles.count <= 4)
    }
    #expect(seen.count == VehicleKind.allCases.count)
    #expect(most >= 2)
    #expect(empty < 60 * 45)
}

@Test func tappingPopsFasterThanLeaningOnIt() {
    func seconds(tapping: Bool) -> Double {
        var g = BalloonGame(seed: 2)
        for i in 0..<(60 * 30) {
            let on = !tapping || i % 40 < 20
            for e in g.step(1 / 60, touches: on ? g.vehicles.filter { $0.kind == .fireTruck }.map(\.centre) : []) {
                if case .vehiclePopped = e { return g.time }
            }
        }
        return .infinity
    }
    #expect(seconds(tapping: true) < seconds(tapping: false))
    #expect(seconds(tapping: false) < 20)
}

@Test func onlyHandsAndArmsCount() {
    // Torso 0.2 high, right arm stretched out to the side.
    var b = BodyShape(neck: [0.6, 0.4], hips: [0.6, 0.6], head: [0.6, 0.3],
                      arms: [(elbow: [0.75, 0.42], wrist: [0.85, 0.42], hand: [0.89, 0.42])])
    #expect(b.isArm([0.88, 0.42]) && b.isArm([0.8, 0.41]))
    #expect(!b.isArm([0.6, 0.3]) && !b.isArm([0.6, 0.2]), "head")
    #expect(!b.isArm([0.62, 0.5]) && !b.isArm([0.55, 0.8]), "body and legs")
    // The other arm wasn't recognised, but something is sticking out there.
    #expect(b.isArm([0.32, 0.45]))
    // A hand held in front of the face counts. The rest of the head still doesn't.
    b.arms = [(elbow: [0.72, 0.42], wrist: [0.66, 0.33], hand: [0.64, 0.3])]
    #expect(b.isArm([0.64, 0.3]))
    #expect(!b.isArm([0.53, 0.24]))
}

private let scanDots: [SIMD2<Double>] = [0.12, 0.5, 0.88].flatMap { y in [0.12, 0.5, 0.88].map { [$0 * Wall.aspect, y] } }
/// Where a slightly tilted camera sees a wall point.
private func seenDot(_ p: SIMD2<Double>) -> SIMD2<Double> {
    let w = 1 + 0.08 * p.x + 0.03 * p.y
    return [(0.1 + 0.42 * p.x + 0.02 * p.y) / w, (0.15 + 0.01 * p.x + 0.6 * p.y) / w]
}

@Test func scanIgnoresStrayDots() throws {
    var seen = scanDots.map(seenDot)
    #expect(Homography.fitIgnoringStrays(from: seen, to: scanDots, within: 0.04)?.used.count == 9)
    seen[2] = [0.1, 0.9]; seen[4] = [0.8, 0.2]
    let found = try #require(Homography.fitIgnoringStrays(from: seen, to: scanDots, within: 0.04))
    #expect(found.used == [0, 1, 3, 5, 6, 7, 8])
    #expect(found.fit.worstError(from: scanDots.map(seenDot), to: scanDots) < 0.001)
}

@Test func scanRefusesDotsSeenOneLate() {
    // The first is not seen at all; each other is seen where the one before it was.
    let seen = scanDots.dropLast().map(seenDot), shown = Array(scanDots.dropFirst())
    #expect(Homography.fitIgnoringStrays(from: seen, to: shown, within: 0.04) == nil)
}

@Test func scanCopesWithTheBottomRowOnFurniture() throws {
    // The bottom row is seen much lower than it should be.
    let seen: [SIMD2<Double>] = [[0.272, 0.302], [0.457, 0.294], [0.638, 0.284], [0.278, 0.440], [0.461, 0.431],
                                 [0.641, 0.420], [0.282, 0.795], [0.471, 0.776], [0.659, 0.760]]
    let found = try #require(Homography.fitIgnoringStrays(from: seen, to: scanDots, within: 0.04))
    #expect(found.used == [0, 1, 2, 3, 4, 5])
    #expect(found.fit.worstError(from: Array(seen.prefix(6)), to: Array(scanDots.prefix(6))) < 0.02)
}

@Test func santaOnlyFliesOverAFinishedPictureAndSometimesDropsAGift() {
    var g = SnowGame(seed: 4), drops = 0, opened = 0
    let sweep = stride(from: 0.0, through: Wall.aspect, by: 0.04).flatMap { x in stride(from: 0.5, through: 1, by: 0.04).map { SIMD2(x, $0) } }
    for _ in 0..<60 {
        #expect(g.santa == nil)
        _ = g.step(0.02, shadow: sweep)
        var flew = false, roundDrops = 0
        while g.celebrating > 0 {
            if g.santa != nil { flew = true; #expect(g.snowOpacity < 0.001) }
            // Only the dropped gift is touched, as soon as it can be.
            let touch = g.gifts.count > 2 ? [g.gifts[2].centre] : []
            for e in g.step(0.02, shadow: touch) {
                if e == .dropped { roundDrops += 1 }
                if e == .opened { opened += 1; #expect(g.gifts[2].height == 0 && g.celebrating > 3) }
            }
        }
        #expect(flew && roundDrops <= 1)
        drops += roundDrops
    }
    #expect((10...30).contains(drops) && opened == drops)
}

@Test func dotsAreFoundBesideSomethingBrighter() {
    let w = 480, h = 360
    var rng = SystemRandomNumberGenerator()
    func picture(_ dot: SIMD2<Double>?, blob: SIMD2<Double>?) -> [Float] {
        (0..<(w * h)).map { i in
            let p = SIMD2(Double(i % w) + 0.5, Double(i / w) + 0.5)
            var v = Float(40 + Double(rng.next() % 5))
            if let dot, simd_distance(p, dot * SIMD2(480, 360)) < 6 { v += 40 }
            if let blob, simd_distance(p, blob * SIMD2(480, 360)) < 25 { v += 150 }
            return v
        }
    }
    let dots = scanDots.map(seenDot)
    // Something much brighter than the dots appears after the dark picture and drifts a little.
    let pictures = dots.enumerated().map { picture($1, blob: [0.055 - 0.0008 * Double($0), 0.562 + 0.0015 * Double($0)]) }
    let found = DotFinder.find(pictures, dark: picture(nil, blob: nil), width: w, height: h)
    for (a, b) in zip(found, dots) { #expect(a.map { simd_distance($0, b) < 0.005 } == true) }
    // With no dots there is nothing to find.
    #expect(DotFinder.find((0..<9).map { _ in picture(nil, blob: [0.05, 0.5]) }, dark: picture(nil, blob: nil), width: w, height: h).allSatisfy { $0 == nil })
}

@Test func carsLeapOverHisShadowGetFasterAndRush() {
    var g = ZoomGame(seed: 3), events: [ZoomEvent] = []
    let arm = (0..<20).map { SIMD2(0.9, 0.45 + Double($0) * 0.028) }
    for _ in 0..<(60 * 40) {
        events += g.step(1 / 60, shadow: arm)
        #expect(g.cars.count <= 9 && g.cars.allSatisfy { $0.hop < 0.25 && (0...1).contains($0.flip) })
    }
    #expect(g.leaps > 20 && events.contains(.rush) && g.pace > 0.8)
    // One leap per car for a thin arm: it is past before it lands.
    #expect(g.leaps <= events.count { $0 == .whizzed })
    // Nobody there: no leaps, and it slows down again.
    let before = g.leaps
    for _ in 0..<(60 * 30) { _ = g.step(1 / 60, shadow: []) }
    #expect(g.leaps == before && g.pace == ZoomGame.Tuning.slowest && !g.cars.isEmpty)
}

@Test func calmZoomStaysSlow() {
    var g = ZoomGame(seed: 3)
    g.calm = true
    let arm = (0..<20).map { SIMD2(0.9, 0.45 + Double($0) * 0.028) }
    for _ in 0..<(60 * 60) { #expect(!g.step(1 / 60, shadow: arm).contains(.rush) && g.cars.count <= 3) }
    #expect(g.pace == ZoomGame.Tuning.slowest && g.leaps > 5)
}

@Test func followingTheRoadNeverCrashes() {
    var g = RaceGame(seed: 5), gates = 0, fastest = 0.0
    for _ in 0..<(60 * 180) {
        // He reacts a little late.
        let events = g.step(1 / 60, target: Wall.aspect / 2 + g.road(at: g.distance - 0.5))
        gates += events.count { $0 == .gate }
        fastest = max(fastest, g.speed)
        #expect(abs(g.road(at: g.distance)) <= 0.451)
    }
    // Crashing after a jump doesn't slow the next stretch.
    #expect(g.crashes == 0 && gates > 5 && fastest > 2.1)
}

@Test func stayingOffTheRoadCrashesAgainAndAgain() {
    var g = RaceGame(seed: 5), turns: [Double] = [], events: [RaceEvent] = []
    for _ in 0..<120 { _ = g.step(1 / 60, target: Wall.aspect / 2) }
    for _ in 0..<(60 * 12) {
        for e in g.step(1 / 60, target: Wall.aspect + 0.2) {
            if case .crashed = e { turns.append(g.crashTurn); events.append(e) }
            if e == .returned { events.append(e); #expect(abs(g.x - g.road(at: g.distance)) < 0.001) }
        }
    }
    #expect(turns.count >= 3 && zip(turns, turns.dropFirst()).allSatisfy { $0 == -$1 })
    #expect(zip(events, events.dropFirst()).allSatisfy { ($0 == .returned) != ($1 == .returned) })
}

@Test func drivingStraightOverARampJumpsThenCrashesOnTheRoad() {
    for calm in [false, true] {
        var g = RaceGame(seed: 7), story: [RaceEvent] = [], kinds: [RaceGame.Crash] = [], highest = 0.0
        g.calm = calm
        for _ in 0..<(60 * 120) {
            let before = g.lift
            for e in g.step(1 / 60, target: Wall.aspect / 2 + g.road(at: g.distance)) {
                if case .landed(let kind) = e { kinds.append(kind) }
                if e != .gate { story.append(e) }
            }
            highest = max(highest, g.lift)
            // Never leaves the road, never snaps up or down, and is down again before a gate.
            #expect(abs(g.x - g.road(at: g.distance)) < g.roadHalf && abs(g.lift - before) < 0.03)
            if g.air != nil { #expect(abs(remainder(g.distance, RaceGame.Tuning.gateEvery)) > 1) }
        }
        #expect(kinds.count >= 4 && g.jumps == kinds.count && g.crashes == 0 && highest > 0.25)
        #expect(Set(kinds.prefix(4)).count == 4 && !kinds.contains(.splash))
        for (i, e) in story.enumerated() {
            switch i % 3 {
            case 0: #expect(e == .jumped)
            case 1: if case .landed = e {} else { Issue.record("expected a landing") }
            default: #expect(e == .returned)
            }
        }
    }
}

@Test func aJumpIsFinishedEvenIfHeLeaves() {
    var g = RaceGame(seed: 7)
    while g.air == nil { _ = g.step(1 / 60, target: Wall.aspect / 2 + g.road(at: g.distance)) }
    for _ in 0..<(60 * 6) { _ = g.step(1 / 60, target: nil) }
    #expect(g.jumps == 1 && g.lift == 0 && g.crash == nil && g.speed == 0)
}

@Test func everyGateLeadsToANewPlace() {
    let every = RaceGame.Tuning.gateEvery
    #expect((0..<6).map { RaceGame(seed: 5).place(at: (Double($0) + 0.5) * every) } == [.country, .city, .farm, .site, .beach, .country])
    // A race can begin in any of them.
    #expect(Set((1...5).map { RaceGame(seed: $0).place(at: 0) }).count == 5)
    // Bins and hydrants only stand in the city.
    var g = RaceGame(seed: 3), seen: Set<RaceGame.Prop.Kind> = []
    while g.distance < every * 5 {
        _ = g.step(1 / 60, target: Wall.aspect / 2 + g.road(at: g.distance))
        for p in g.props {
            seen.insert(p.kind)
            #expect((p.kind == .bin || p.kind == .hydrant) == (g.place(at: p.z) == .city))
        }
    }
    #expect(seen.count == RaceGame.Prop.Kind.allCases.count)
}

@Test func steppingOutOfThePictureCrashes() {
    var g = RaceGame(seed: 5)
    for _ in 0..<120 { _ = g.step(1 / 60, target: Wall.aspect / 2) }
    for i in 0..<20 { _ = g.step(1 / 60, target: Wall.aspect / 2 + 0.03 * Double(i)) }
    for _ in 0..<60 { _ = g.step(1 / 60, target: nil) }
    #expect(g.crashes == 1 && g.crashSide == 1)
}

@Test func theCarStopsWhenHisShadowLeaves() {
    var g = RaceGame(seed: 9)
    func middle() -> Double { Wall.aspect / 2 + g.road(at: g.distance) }
    for _ in 0..<60 { _ = g.step(1 / 60, target: nil) }
    #expect(g.distance == 0)
    for _ in 0..<300 { _ = g.step(1 / 60, target: middle()) }
    let cruising = g.speed
    // Losing him for a moment doesn't brake.
    for _ in 0..<30 { _ = g.step(1 / 60, target: nil) }
    #expect(g.speed >= cruising)
    for _ in 0..<(60 * 3) { _ = g.step(1 / 60, target: nil) }
    let stopped = g.distance
    for _ in 0..<60 { _ = g.step(1 / 60, target: nil) }
    #expect(g.speed == 0 && g.distance == stopped && g.crashes == 0)
    for _ in 0..<120 { _ = g.step(1 / 60, target: middle()) }
    #expect(g.speed > 1)
}

@Test func crashesVaryAndBurstThingsBesideTheRoad() {
    var g = RaceGame(seed: 2), kinds: [RaceGame.Crash] = [], bursts = 0
    while kinds.count < 12 {
        // On the road for a while, then off it, left and right in turn.
        for _ in 0..<150 { _ = g.step(1 / 60, target: Wall.aspect / 2 + g.road(at: g.distance)) }
        for _ in 0..<150 {
            for e in g.step(1 / 60, target: Wall.aspect / 2 + g.road(at: g.distance) + (kinds.count % 2 == 0 ? 0.6 : -0.6)) {
                if case .crashed(let kind) = e { kinds.append(kind) }
                if case .burst = e { bursts += 1 }
            }
            #expect(abs(g.x) < 0.85 && g.props.count < 60 && g.bursts.count < 8)
        }
    }
    #expect(Set(kinds.prefix(5)).count == 5)
    #expect(bursts >= 3)
    // Down the middle, nothing is hit.
    var clean = RaceGame(seed: 2)
    for _ in 0..<(60 * 60) { _ = clean.step(1 / 60, target: Wall.aspect / 2 + clean.road(at: clean.distance)) }
    #expect(clean.crashes == 0 && clean.bursts.isEmpty)
}

@Test func theHammerCracksThenBreaksThings() {
    var g = SmashGame(seed: 6)
    #expect(g.things.count == 3 && Set(g.things.map(\.kind)).count == 3)
    // Nobody there, or a hand far away: nothing happens.
    for _ in 0..<120 { #expect(g.step(1 / 60, hand: nil).isEmpty && g.hand == nil) }
    for _ in 0..<120 { #expect(g.step(1 / 60, hand: [0.89, 0.1]).isEmpty) }
    // The hand is below, and only the head reaches.
    let kind = g.things.first { $0.place == 1 }!.kind
    var events: [SmashEvent] = []
    for _ in 0..<120 { events += g.step(1 / 60, hand: [0.89, 0.98]) }
    #expect(events == [.cracked(kind), .cracked(kind), .broke(kind)] && g.smashed == 1 && g.things.count == 2 && g.broken.count == 1)
    for _ in 0..<180 { _ = g.step(1 / 60, hand: [0.89, 0.1]) }
    #expect(g.things.count == 3 && g.things.first { $0.place == 1 }!.kind != kind && Set(g.things.map(\.kind)).count == 3)
    // Going on for long enough brings a party, but not in calm mode.
    var party = false
    for i in 0..<(60 * 90) { party = g.step(1 / 60, hand: [SmashGame.Tuning.places[i / 120 % 3], 0.9]).contains(.party) || party }
    #expect(party)
}
