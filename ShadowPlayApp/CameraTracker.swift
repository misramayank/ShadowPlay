import AVFoundation
import ShadowPlayCore
import Vision
import simd

nonisolated struct TrackedHand: Sendable, Identifiable {
    var id: String
    var image: SIMD2<Double>
    var room: SIMD3<Double>
    var wall: SIMD2<Double>?
    var confidence: Double
}

nonisolated struct TrackedHead: Sendable {
    var wall: SIMD2<Double>
    var radius: Double
}

nonisolated struct TrackResult: Sendable {
    var time = 0.0
    /// False when only the shadow was measured in this frame.
    var hasBodies = false
    /// Camera exposure to finished tracking, in seconds.
    var delay = 0.0
    /// The part of the delay before tracking started, and how many old frames were skipped to get here.
    var age = 0.0
    var skipped = 0
    /// Nobody has been here for a while, so only some frames are looked at.
    var resting = false
    var hands: [TrackedHand] = []
    /// Only faces turned towards the phone and projector.
    var heads: [TrackedHead] = []
    /// Neck to hip in metres, for each body seen.
    var torsos: [Double] = []
    /// How many people were recognised.
    var bodies = 0
    var player: SIMD3<Double>?
    /// Shadow of everything that was not there in the empty room, as wall points.
    var silhouette: [SIMD2<Double>] = []
    /// The part of the silhouette that is the player's hands and arms.
    var arms: [SIMD2<Double>] = []
    /// The arm shadow furthest from the player's body: most likely a hand.
    var tip: SIMD2<Double>?
}

nonisolated struct TrackConfig: Sendable {
    var map: WallMap?
    var emptyRoom: [Float] = []
    var childOnly = false
    /// A longer torso than this, in metres, counts as a grown-up.
    var childTorso = 0.40
}

/// Several frames averaged together, used while calibrating.
nonisolated struct Capture: Sendable {
    static let lumaWidth = 480, lumaHeight = 360
    var luma = [Float](repeating: 0, count: lumaWidth * lumaHeight)
    var depth: [Float] = []
    var depthWidth = 0, depthHeight = 0
    var intrinsics: Intrinsics?
}

/// Runs the LiDAR camera and finds hands. All mutable state is only touched on `queue`.
nonisolated final class CameraTracker: NSObject, AVCaptureDataOutputSynchronizerDelegate, @unchecked Sendable {
    enum Failure: String, Error {
        case noLiDAR = "This device has no LiDAR camera, so tracking is off."
        case noPermission = "Camera access is off. Turn it on in Settings > Apps > Shadow Play."
        case setup = "The camera could not be set up."
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera", qos: .userInteractive)
    private let video = AVCaptureVideoDataOutput()
    private let depth = AVCaptureDepthDataOutput()
    private var sync: AVCaptureDataOutputSynchronizer?
    private let bodyRequest = VNDetectHumanBodyPoseRequest()
    private let faceRequest = VNDetectFaceRectanglesRequest()
    private var config = TrackConfig()
    private var frame = 0
    private var skipped = 0
    private var presence = Presence()
    private var arrived = 0
    /// Bodies from the last time they were seen. Bodies are only looked for every other frame.
    private var shapes: [(shape: BodyShape, isPlayer: Bool)] = []
    private var shapesTime = 0.0
    private var onResult: (@Sendable (TrackResult) -> Void)?

    private var newShapes: [(shape: BodyShape, isPlayer: Bool)] = []
    private var capture: (sum: Capture, counts: [Float], left: Int, total: Int,
                          done: CheckedContinuation<Capture, Never>)?

    func set(_ new: TrackConfig) { queue.async { self.config = new } }

    func start(onResult: @escaping @Sendable (TrackResult) -> Void) async throws {
        guard AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back) != nil
        else { throw Failure.noLiDAR }
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Failure.noPermission }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                self.onResult = onResult
                do { try self.configure(); self.session.startRunning(); done.resume() }
                catch { done.resume(throwing: error) }
            }
        }
    }

    private func configure() throws {
        guard let device = AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { throw Failure.setup }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .inputPriority
        guard session.canAddInput(input), session.canAddOutput(video) else { throw Failure.setup }
        session.addInput(input)

        // 4:3, so picture and depth cover the same view.
        let formats = device.formats.filter { f in
            let d = f.formatDescription.dimensions
            return d.width * 3 == d.height * 4 && (1200...2016).contains(d.width)
                && f.formatDescription.mediaSubType.rawValue == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                && !f.supportedDepthDataFormats.isEmpty
        }
        guard let format = formats.max(by: { $0.formatDescription.dimensions.width < $1.formatDescription.dimensions.width }),
              let depthFormat = format.supportedDepthDataFormats
                .filter({ $0.formatDescription.mediaSubType.rawValue == kCVPixelFormatType_DepthFloat16 })
                .max(by: { $0.formatDescription.dimensions.width < $1.formatDescription.dimensions.width })
        else { throw Failure.setup }
        try device.lockForConfiguration()
        device.activeFormat = format
        device.activeDepthDataFormat = depthFormat
        device.unlockForConfiguration()

        video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        session.addOutput(video)
        guard session.canAddOutput(depth) else { throw Failure.setup }
        session.addOutput(depth)
        depth.isFilteringEnabled = true
        video.connection(with: .video)?.preferredVideoStabilizationMode = .off

        let sync = AVCaptureDataOutputSynchronizer(dataOutputs: [video, depth])
        sync.setDelegate(self, queue: queue)
        self.sync = sync
    }

    /// Averages the next few frames.
    func capture(frames: Int) async -> Capture {
        await withCheckedContinuation { done in
            queue.async { self.capture = (Capture(), [], frames, frames, done) }
        }
    }

    // MARK: Each frame

    func dataOutputSynchronizer(_ s: AVCaptureDataOutputSynchronizer,
                                didOutput data: AVCaptureSynchronizedDataCollection) {
        guard let v = data.synchronizedData(for: video) as? AVCaptureSynchronizedSampleBufferData,
              let d = data.synchronizedData(for: depth) as? AVCaptureSynchronizedDepthData,
              !v.sampleBufferWasDropped, !d.depthDataWasDropped,
              let picture = CMSampleBufferGetImageBuffer(v.sampleBuffer) else { return }
        arrived += 1
        // Five looks a second are enough to notice him coming back.
        if capture == nil, presence.resting, !arrived.isMultiple(of: 6) { return }
        // When tracking falls behind, frames queue up and everything lags. Skip old ones to catch up, but never all of them.
        let age = CMClockGetTime(CMClockGetHostTimeClock()).seconds - v.timestamp.seconds
        if capture == nil, age > 0.08, skipped < 3 { skipped += 1; return }
        let late = skipped
        skipped = 0
        let depthData = d.depthData.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
        let map = DepthMap(depthData.depthDataMap)

        if capture != nil {
            addToCapture(picture, map, depthData.cameraCalibrationData)
            return
        }
        frame += 1
        // Body tracking is what heats the phone, and the shadow comes from LiDAR, so do it every other frame.
        var result = frame.isMultiple(of: 2) ? track(picture, map) : TrackResult()
        result.time = v.timestamp.seconds
        result.age = age
        result.skipped = late
        if frame.isMultiple(of: 2), !newShapes.isEmpty { shapes = newShapes; shapesTime = result.time }
        if result.time - shapesTime > 0.5 { shapes = [] }
        addSilhouette(to: &result, map)
        if config.map == nil { presence = Presence() }
        else { presence.add(shadow: result.silhouette.count, bodies: result.bodies, time: result.time) }
        result.resting = presence.resting
        result.delay = CMClockGetTime(CMClockGetHostTimeClock()).seconds - result.time
        onResult?(result)
    }

    private func addToCapture(_ picture: CVPixelBuffer, _ map: DepthMap, _ calibration: AVCameraCalibrationData?) {
        guard var c = capture else { return }
        capture = nil
        if c.sum.depth.count != map.values.count {
            c.sum.depth = [Float](repeating: 0, count: map.values.count)
            c.counts = c.sum.depth
            c.sum.depthWidth = map.width; c.sum.depthHeight = map.height
        }
        for (i, z) in map.values.enumerated() where z.isFinite && z > 0.1 {
            c.sum.depth[i] += z; c.counts[i] += 1
        }
        if let k = calibration {
            let m = k.intrinsicMatrix, size = k.intrinsicMatrixReferenceDimensions
            c.sum.intrinsics = Intrinsics(fx: Double(m[0][0]) / size.width, fy: Double(m[1][1]) / size.height,
                                          cx: Double(m[2][0]) / size.width, cy: Double(m[2][1]) / size.height)
        }
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        if let base = CVPixelBufferGetBaseAddressOfPlane(picture, 0)?.assumingMemoryBound(to: UInt8.self) {
            let stride = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
            let w = CVPixelBufferGetWidthOfPlane(picture, 0), h = CVPixelBufferGetHeightOfPlane(picture, 0)
            for y in 0..<Capture.lumaHeight {
                let row = base + (y * h / Capture.lumaHeight) * stride
                for x in 0..<Capture.lumaWidth {
                    c.sum.luma[y * Capture.lumaWidth + x] += Float(row[x * w / Capture.lumaWidth]) / Float(c.total)
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(picture, .readOnly)
        c.left -= 1
        if c.left > 0 { capture = c; return }
        for i in c.sum.depth.indices { c.sum.depth[i] = c.counts[i] > 0 ? c.sum.depth[i] / c.counts[i] : .nan }
        c.done.resume(returning: c.sum)
    }

    private struct Body {
        var points: [VNHumanBodyPoseObservation.JointName: VNRecognizedPoint]
        var depth: Double
        var torso: Double?
        var centre: SIMD3<Double>
    }

    private func track(_ picture: CVPixelBuffer, _ depthMap: DepthMap) -> TrackResult {
        var result = TrackResult()
        newShapes = []
        guard let map = config.map else { return result }
        result.hasBodies = true
        try? VNImageRequestHandler(cvPixelBuffer: picture, orientation: .up).perform([bodyRequest, faceRequest])

        func place(_ p: VNRecognizedPoint) -> SIMD2<Double> { [p.location.x, 1 - p.location.y] }

        let bodies: [Body] = (bodyRequest.results ?? []).compactMap { seen in
            guard let points = try? seen.recognizedPoints(.all) else { return nil }
            let good = points.filter { $0.value.confidence > 0.25 }
            let trunk = [.neck, .leftShoulder, .rightShoulder, .root].compactMap { good[$0] }
            let depths = trunk.compactMap { depthMap.near(place($0)) }.sorted()
            guard let first = trunk.first, !depths.isEmpty else { return nil }
            let z = depths[depths.count / 2]
            var torso: Double?
            if let neck = good[.neck], let hip = good[.root] {
                torso = simd_distance(map.intrinsics.point(at: place(neck), depth: z),
                                      map.intrinsics.point(at: place(hip), depth: z))
            }
            return Body(points: good, depth: z, torso: torso, centre: map.intrinsics.point(at: place(first), depth: z))
        }
        result.torsos = bodies.compactMap(\.torso)
        result.bodies = bodies.count

        // Faces are blacked out, whoever is playing. Backs of heads need no protection.
        for face in faceRequest.results ?? [] where face.confidence > 0.5 {
            let at = SIMD2(face.boundingBox.midX, 1 - face.boundingBox.midY)
            guard let z = depthMap.near(at) else { continue }
            let p = map.intrinsics.point(at: at, depth: z)
            if let wall = map.shadow(of: p), let side = map.shadow(of: p + [0.15, 0, 0]) {
                result.heads.append(TrackedHead(wall: wall, radius: simd_distance(wall, side)))
            }
        }

        var players = bodies.sorted { $0.centre.x < $1.centre.x }
        if config.childOnly {
            let child = players.filter { ($0.torso ?? 9) < config.childTorso }.min { $0.torso! < $1.torso! }
            players = child.map { [$0] } ?? []
        }
        result.player = players.first?.centre

        // Picture heights, so distances are the same in both directions.
        func flat(_ p: SIMD2<Double>) -> SIMD2<Double> { [p.x * 4 / 3, p.y] }
        func limb(_ b: Body, _ wrist: VNHumanBodyPoseObservation.JointName, _ elbow: VNHumanBodyPoseObservation.JointName)
            -> (elbow: SIMD2<Double>?, wrist: SIMD2<Double>, hand: SIMD2<Double>)? {
            guard let w = b.points[wrist].map({ flat(place($0)) }) else { return nil }
            let e = b.points[elbow].map { flat(place($0)) }
            return (e, w, e.map { w + (w - $0) * 0.45 } ?? w)
        }
        for b in bodies {
            guard let neck = b.points[.neck].map({ flat(place($0)) }) else { continue }
            // Hips are often hidden by the bed: guess them from the shoulders.
            let shoulders = [b.points[.leftShoulder], b.points[.rightShoulder]].compactMap { $0 }.map { flat(place($0)) }
            let width = shoulders.count == 2 ? simd_distance(shoulders[0], shoulders[1]) : 0.1
            let hips = b.points[.root].map { flat(place($0)) } ?? neck + [0, max(0.08, width * 1.5)]
            let head = (b.points[.nose] ?? b.points[.leftEar] ?? b.points[.rightEar]).map { flat(place($0)) }
            let shape = BodyShape(neck: neck, hips: hips, head: head,
                                  arms: [limb(b, .leftWrist, .leftElbow), limb(b, .rightWrist, .rightElbow)].compactMap { $0 })
            newShapes.append((shape, players.contains { $0.centre == b.centre }))
        }
        for (i, b) in players.enumerated() {
            for (side, wristName, elbowName) in [("L", VNHumanBodyPoseObservation.JointName.leftWrist, .leftElbow),
                                                 ("R", .rightWrist, VNHumanBodyPoseObservation.JointName.rightElbow)] {
                guard let wrist = b.points[wristName] else { continue }
                var at = place(wrist)
                // The hand is a little past the wrist, away from the elbow.
                if let elbow = b.points[elbowName] { at += (at - place(elbow)) * 0.35 }
                // A small hand can slip between depth samples: try the wrist, then the body.
                // Skip samples that match the empty room, which are the wall behind the hand.
                let z = [at, place(wrist)].compactMap { depthMap.near($0, inFrontOf: config.emptyRoom) }
                    .first { abs($0 - b.depth) < 0.7 } ?? b.depth
                let room = map.intrinsics.point(at: at, depth: z)
                result.hands.append(TrackedHand(id: "\(i)\(side)", image: at, room: room, wall: map.shadow(of: room),
                                                confidence: Double(wrist.confidence)))
            }
        }

        return result
    }

    private func addSilhouette(to result: inout TrackResult, _ depthMap: DepthMap) {
        guard let map = config.map else { return }
        if config.emptyRoom.count == depthMap.values.count {
            let w = depthMap.width
            var furthest = 0.0
            func isNew(_ i: Int) -> Bool {
                let z = depthMap.values[i]
                return z.isFinite && z > 0.1 && config.emptyRoom[i] - z > 0.10
            }
            for y in stride(from: 2, to: depthMap.height - 2, by: 4) {
                for x in stride(from: 2, to: w - 2, by: 4) {
                    let i = y * w + x
                    // Neighbours must agree, so single noisy samples are ignored.
                    guard isNew(i), isNew(i + 1), isNew(i + w), isNew(i - 1), isNew(i - w) else { continue }
                    let image = SIMD2((Double(x) + 0.5) / Double(w), (Double(y) + 0.5) / Double(depthMap.height))
                    let p = map.intrinsics.point(at: image, depth: Double(depthMap.values[i]))
                    if let s = map.shadow(of: p), (0...Wall.aspect).contains(s.x), (0...1).contains(s.y) {
                        result.silhouette.append(s)
                        // Each point belongs to the nearest person.
                        let q = SIMD2(image.x * 4 / 3, image.y)
                        if let owner = shapes.min(by: { $0.shape.distance(to: q) < $1.shape.distance(to: q) }), owner.isPlayer, owner.shape.isArm(q) {
                            result.arms.append(s)
                            let away = owner.shape.distance(to: q)
                            if away > furthest { furthest = away; result.tip = s }
                        }
                    }
                }
            }
        }
    }
}

/// A copy of one depth frame, in metres.
nonisolated struct DepthMap {
    let width, height: Int
    let values: [Float]

    init(_ buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        width = w; height = h
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { values = []; return }
        values = [Float](unsafeUninitializedCapacity: w * h) { out, count in
            for y in 0..<h {
                let row = (base + y * stride).assumingMemoryBound(to: Float.self)
                for x in 0..<w { out[y * w + x] = row[x] }
            }
            count = w * h
        }
    }

    /// Depth of the nearest thing around an image point.
    func near(_ p: SIMD2<Double>, inFrontOf empty: [Float] = []) -> Double? {
        guard p.x.isFinite, p.y.isFinite, (0...1).contains(p.x), (0...1).contains(p.y) else { return nil }
        let cx = Int(p.x * Double(width)), cy = Int(p.y * Double(height))
        var found: [Float] = []
        for y in max(0, cy - 3)...min(height - 1, max(0, cy + 3)) {
            for x in max(0, cx - 3)...min(width - 1, max(0, cx + 3)) {
                let z = values[y * width + x]
                guard z.isFinite, z > 0.1 else { continue }
                if empty.count == values.count, empty[y * width + x] - z < 0.08 { continue }
                found.append(z)
            }
        }
        guard found.count >= 6 else { return nil }
        return Double(found.sorted()[found.count / 4])
    }
}
