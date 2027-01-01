import AVFoundation
import ShadowPlayCore
import SwiftUI
import simd

/// The grown-up's screen on the phone.
struct ControlView: View {
    @Bindable var model: PlayModel

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 8) {
                camera
                wall
            }
            ScrollView { controls.padding(.vertical, 8) }
                .frame(width: 330)
        }
        .padding(.horizontal, 8)
        .background(.black)
        .task { await model.start() }
    }

    @ViewBuilder private var camera: some View {
        if !model.isDemo {
            CameraPreview(session: model.camera.session)
                .overlay { HandMarks(model: model) }
                .aspectRatio(4 / 3, contentMode: .fit)
                .accessibilityLabel("Camera view")
        }
    }

    private var wall: some View {
        GeometryReader { geo in
            WallView(model: model)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { model.touchWall([$0.location.x / geo.size.width * Wall.aspect, $0.location.y / geo.size.height]) }
                    .onEnded { _ in model.touchWall(nil) })
        }
        .aspectRatio(Wall.aspect, contentMode: .fit)
        .overlay { Rectangle().stroke(.gray, lineWidth: 1) }
    }

    @ViewBuilder private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            GamePicker(model: model)
            Label(model.projectorConnected ? "Projector connected" : "Projector not connected",
                  systemImage: model.projectorConnected ? "checkmark.circle.fill" : "cable.connector")
                .foregroundStyle(model.projectorConnected ? .green : .orange)
            Text(model.message).font(.callout)

            switch model.phase {
            case .setup:
                big("Scan the wall") { Task { await model.scanWall() } }
                    .disabled(!model.cameraReady || !model.projectorConnected)
            case .scanning:
                ProgressView()
            case .finding(let step):
                Text("Dot \(step + 1) of 4").font(.headline)
                Button("Cancel") { model.cancelFineTune() }.frame(minHeight: 44)
            case .playing:
                play
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var play: some View {
        if model.phoneMoved {
            Label("The phone has moved, so shadows won't line up. Clear the room and scan again.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            big("Scan the wall again") { Task { await model.scanWall() } }.disabled(!model.projectorConnected)
        }
        if model.outside { Label("He has left the safe spot", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
        big(model.paused ? "Play" : "Pause") { model.togglePause() }
        if model.mode == .draw { big("Clear the drawing") { model.clearDrawing() } }
        if model.mode == .jigsaw {
            Text("Puzzle pieces")
            Picker("Puzzle pieces", selection: $model.puzzlePieces) {
                ForEach(JigsawGame.Tuning.sizes, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.segmented)
        }
        Score(model: model)
        if !model.isDemo {
            Stats(model: model)
            Toggle("Only follow the child", isOn: $model.childOnly)
            Toggle("Head and body count too", isOn: $model.wholeShadow)
            Toggle("Black out faces turned to the projector", isOn: $model.headBlackout)
            Toggle("Show hand rings", isOn: $model.showDots)
            slider("Look ahead", value: $model.lookAhead, in: 0...0.2, text: "\(Int(model.lookAhead * 1000)) ms")
            Button(model.safeSpot == nil ? "Set safe spot where he is now" : "Clear safe spot") {
                if model.safeSpot == nil { model.setSafeSpot() } else { model.clearSafeSpot() }
            }.frame(minHeight: 44)
            slider("Safe spot size", value: $model.safeRadius, in: 0.3...1.2, text: String(format: "%.1f m", model.safeRadius))
        }
        Toggle("Music", isOn: $model.music)
        Toggle("Calm (slower, no parties)", isOn: $model.calm)
        slider("Brightness", value: $model.brightness, in: 0.25...1, text: "\(Int(model.brightness * 100))%")
        if !model.isDemo {
            Button("Fine-tune the aim (4 red dots)") { model.fineTune() }.frame(minHeight: 44)
            if !model.phoneMoved {
                Button("Scan the wall again") { Task { await model.scanWall() } }
                    .frame(minHeight: 44).disabled(!model.projectorConnected)
            }
        }
    }

    private func big(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 44) }
            .buttonStyle(.borderedProminent)
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text(title); Spacer(); Text(text).foregroundStyle(.secondary) }
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }
}

// Anything that changes many times a second lives in its own small view below.
// Reading it in ControlView would rebuild the buttons every frame and swallow taps.

private struct GamePicker: View {
    let model: PlayModel
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 4), spacing: 8) {
            ForEach(PlayModel.Mode.allCases, id: \.self) { mode in
                let chosen = model.mode == mode
                Button { model.mode = mode } label: {
                    Text(mode.rawValue).font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(chosen ? .black : .white)
                        .background(chosen ? .yellow : Color(white: 0.2), in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}

private struct HandMarks: View {
    let model: PlayModel
    var body: some View {
        GeometryReader { geo in
            ForEach(model.latest.hands) { hand in
                Circle().stroke(hand.id.hasSuffix("L") ? .white : .yellow, lineWidth: 3)
                    .frame(width: 22, height: 22)
                    .position(x: hand.image.x * geo.size.width, y: hand.image.y * geo.size.height)
            }
        }
    }
}

private struct Score: View {
    let model: PlayModel
    var body: some View {
        switch model.mode {
        case .pop: Text("Popped: \(model.game.popped)").font(.headline)
        case .jigsaw: Text("Puzzles finished: \(model.jigsaw.finished)").font(.headline)
        case .zoom: Text("Cars that leapt: \(model.zoom.leaps)").font(.headline)
        case .smash: Text("Things smashed: \(model.smash.smashed)").font(.headline)
        case .race: Text("Gates passed: \(model.race.gates)").font(.headline)
        case .draw: EmptyView()
        case .snow: Text("Pictures uncovered: \(model.snow.finished)").font(.headline)
        }
    }
}

private struct Stats: View {
    let model: PlayModel
    var body: some View {
        let r = model.latest
        let sure = r.hands.map { "\(Int($0.confidence * 100))%" }.joined(separator: ", ")
        let torsos = r.torsos.map { "\(Int($0 * 100)) cm" }.joined(separator: ", ")
        Text("""
        \(Int(model.fps)) frames a second, \(Int(r.delay * 1000)) ms tracking delay
        Hands: \(sure.isEmpty ? "none" : sure)
        Neck to hip: \(torsos.isEmpty ? "nobody" : torsos)
        """)
        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            // The app is locked to the sensor's own orientation.
            if let c = preview.connection, c.isVideoRotationAngleSupported(0) { c.videoRotationAngle = 0 }
        }
    }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ view: Preview, context: Context) { view.setNeedsLayout() }
}
