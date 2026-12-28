import GameCoreAudio
import ShadowPlayCore

/// Music and sound effects. They play through the projector when it is connected.
final class Feedback {
    private let audio = ProceduralAudioEngine(
        subsystem: "shadowplay", voicing: .lyric,
        initialProfile: AudioProfile(id: "garden", rootMIDINote: 55, scale: [0, 2, 4, 7, 9],
                                     motif: [0, 4, 7, 9, 7, 4, 7, 2], tempo: 96, timbre: .warm,
                                     pulseEvery: 4, droneInterval: 7))
    private var step = 0
    private var lastBounce = 0.0

    func start() {
        audio.setMusicVolume(0.4)
        audio.start()
    }

    func setMusic(_ on: Bool) { audio.setMusicActive(on) }

    /// The music fills out as the bar fills.
    func setMood(progress: Double, party: Bool) {
        audio.setGameState(progress: party ? 1 : Float(progress), tension: party ? 0.6 : 0)
    }

    func play(_ event: GameEvent, at time: Double) {
        switch event {
        case .popped(let f):
            // Each pop is the next note up, so a run of pops makes a tune.
            let n = step % 5
            step += 1
            switch f.kind {
            case .bubble:
                notes([(n, 2)], .glass, gain: 0.2, length: 0.09, end: 1.6)
            case .giant:
                notes([(0, 0), (2, 0), (4, 0), (0, 1), (2, 1)], .bell, gain: 0.24, length: 0.35, end: 1, gap: 0.06)
                thump(gain: 0.5)
            case .fast:
                notes([(n, 1), (n, 2)], .crystalline, gain: 0.24, length: 0.14, end: 1.2, gap: 0.05)
                thump(gain: 0.25)
            case .balloon:
                notes([(n, 1)], .bell, gain: 0.24, length: 0.3, end: 1)
                thump(gain: 0.35)
            }
        case .hit:
            notes([(0, 0), (3, 0)], .hollow, gain: 0.35, length: 0.16, end: 1.5, gap: 0.05)
        case .bounced:
            guard time - lastBounce > 0.12 else { return }
            lastBounce = time
            notes([(step % 5, 0)], .hollow, gain: 0.16, length: 0.08, end: 1.4)
        case .vehicleComing(let kind):
            if kind == .fireTruck { siren() } else if kind.hasSiren { siren(short: true) } else if kind.isRacer { zoom() } else { truckHorn() }
        case .vehicleHit(let kind):
            thump(gain: 0.4)
            notes(kind.hasSiren ? [(3, 1), (1, 1), (3, 1)] : [(0, 1), (0, 1)], .hollow, gain: 0.24, length: 0.12, end: 1, gap: 0.14)
        case .vehiclePopped(let kind, _):
            thump(gain: 0.55)
            notes(kind.isRacer ? [(2, 1), (4, 1), (2, 2)] : [(0, 1), (2, 1), (4, 1), (0, 2), (2, 2)], .bell, gain: 0.26, length: 0.35, end: 1, gap: 0.07)
        case .party:
            notes([(0, 1), (2, 1), (3, 1), (0, 2), (3, 1), (0, 2)], .bell, gain: 0.24, length: 0.3, end: 1, gap: 0.12)
        }
    }

    func play(_ event: JigsawEvent) {
        switch event {
        case .grabbed: notes([(1, 1)], .warm, gain: 0.25, length: 0.12, end: 1.2)
        case .placed:
            thump(gain: 0.45)
            notes([(step % 5, 1), ((step + 2) % 5, 1)], .bell, gain: 0.26, length: 0.35, end: 1, gap: 0.09)
            step += 1
        case .finished: notes([(0, 1), (2, 1), (3, 1), (0, 2), (3, 1), (0, 2)], .bell, gain: 0.24, length: 0.35, end: 1, gap: 0.14)
        case .started: notes([(0, 0), (2, 0)], .warm, gain: 0.2, length: 0.25, end: 1, gap: 0.12)
        }
    }

    func truckHorn() { notes([(0, 0), (0, 0)], .warm, gain: 0.2, length: 0.16, end: 1, gap: 0.24) }
    /// A gentle nee-naw.
    func siren(short: Bool = false) {
        notes(Array([(3, 0), (1, 0), (3, 0), (1, 0), (3, 0), (1, 0)].prefix(short ? 2 : 6)), .hollow, gain: 0.17, length: 0.3, end: 1, gap: 0.34)
    }
    /// A racing car going past.
    private func zoom() {
        notes([(0, -1)], .metallic, gain: 0.2, length: 0.5, end: 2.2)
        notes([(0, -1)], .hollow, gain: 0.16, length: 0.6, end: 1.8)
    }
    func confirm() { notes([(2, 1)], .bell, gain: 0.25, length: 0.25, end: 1) }

    private func thump(gain: Float) { notes([(0, -1)], .hollow, gain: gain, length: 0.06, end: 0.5) }

    private func notes(_ list: [(Int, Int)], _ timbre: SynthTimbre, gain: Float, length: Double, end: Float, gap: Double = 0) {
        audio.trigger(AudioEffectSpec(voices: list.enumerated().map { i, n in
            ScaleVoiceSpec(scaleIndex: n.0, octave: n.1, timbre: timbre, gain: gain, pan: 0, duration: length,
                           delay: Double(i) * gap, endRatio: end)
        }))
    }
}
