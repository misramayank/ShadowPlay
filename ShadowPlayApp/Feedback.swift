import GameCoreAudio
import ShadowPlayCore

/// Music and sound effects. They play through the projector when it is connected.
final class Feedback {
    private static let garden = AudioProfile(id: "garden", rootMIDINote: 55, scale: [0, 2, 4, 7, 9],
                                             motif: [0, 4, 7, 9, 7, 4, 7, 2], tempo: 96, timbre: .warm,
                                             pulseEvery: 4, droneInterval: 7)
    /// For the snow game. The engine's own music stays off, because it would shift the pitch of the carols.
    /// It has all twelve notes, so a scale index is simply a semitone.
    private static let christmas = AudioProfile(id: "christmas", rootMIDINote: 55, scale: Array(0..<12), motif: [0],
                                                tempo: 96, timbre: .warm, pulseEvery: 4, droneInterval: 7)
    private let audio = ProceduralAudioEngine(subsystem: "shadowplay", voicing: .lyric, initialProfile: garden)
    private var snow = false
    private var carols = Carols()
    private var musicOn = false
    private var step = 0
    private var lastBounce = 0.0
    private var lastSweep = 0.0
    private var lastWhizz = 0.0

    func start() {
        audio.setMusicVolume(0.4)
        audio.start()
    }

    func setMusic(_ on: Bool) {
        musicOn = on
        audio.setMusicActive(on && !snow)
    }

    /// The snow game has carols; the others have the engine's own music.
    func setSnow(_ on: Bool) {
        guard on != snow else { return }
        snow = on
        audio.setMusicActive(musicOn && !on)
        audio.setProfile(on ? Self.christmas : Self.garden)
        if on { carols.play(0) }
    }

    /// The music fills out as the bar fills.
    func setMood(progress: Double, party: Bool) {
        audio.setGameState(progress: party ? 1 : Float(progress), tension: party ? 0.6 : 0)
    }

    /// Call on every frame while the snow game is playing.
    func playCarols(_ dt: Double) {
        guard musicOn, snow else { return }
        let voices = carols.advance(dt).map { n in
            switch n.part {
            case .tune: voice(n.semitone + 12, .bell, gain: 0.17, length: max(0.25, n.seconds * 0.95), delay: n.delay)
            case .bass: voice(n.semitone, .warm, gain: 0.10, length: n.seconds * 0.9, delay: n.delay)
            case .bell: voice(n.semitone + 48, .glass, gain: 0.015, length: 0.06, delay: n.delay)
            }
        }
        if !voices.isEmpty { audio.trigger(AudioEffectSpec(voices: voices)) }
    }

    /// A note by semitone. Only right with the Christmas profile.
    private func voice(_ semitone: Int, _ timbre: SynthTimbre, gain: Float, length: Double, delay: Double, end: Float = 1) -> ScaleVoiceSpec {
        let octave = Int((Double(semitone) / 12).rounded(.down))
        return ScaleVoiceSpec(scaleIndex: semitone - octave * 12, octave: octave, timbre: timbre, gain: gain, pan: 0,
                              duration: length, delay: delay, endRatio: end)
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

    func play(_ event: DrawEvent) {
        switch event {
        case .wiped: wipe()
        case .picked(DrawGame.Tuning.rainbow):
            notes([(0, 1), (1, 1), (2, 1), (3, 1), (4, 1), (0, 2)], .bell, gain: 0.24, length: 0.25, end: 1, gap: 0.08)
        case .picked(let colour): notes([(colour % 5, 1 + colour / 5)], .bell, gain: 0.26, length: 0.3, end: 1)
        }
    }
    func play(_ event: SnowEvent, at time: Double) {
        switch event {
        case .swept:
            guard time - lastSweep > 0.2 else { return }
            lastSweep = time
            notes([(step % 5, 2)], .glass, gain: 0.1, length: 0.08, end: 1.3)
            step += 1
        case .revealed: jingleBells()
        case .opened:
            thump(gain: 0.45)
            notes([(0, 1), (2, 1), (4, 1), (0, 2)], .bell, gain: 0.24, length: 0.3, end: 1, gap: 0.07)
        case .dropped: notes([(4, 2), (2, 2), (0, 2)], .glass, gain: 0.14, length: 0.25, end: 1, gap: 0.15)
        case .snowed: notes([(4, 2), (3, 2), (2, 2), (1, 2), (0, 2)], .glass, gain: 0.12, length: 0.2, end: 1, gap: 0.14)
        }
    }
    func play(_ event: ZoomEvent, at time: Double) {
        switch event {
        case .whizzed:
            // Soft and not for every car, or it would drown the music.
            guard time - lastWhizz > 1.6 else { return }
            lastWhizz = time
            notes([(0, -1)], .hollow, gain: 0.09, length: 0.5, end: 2)
        case .leapt(let kind):
            lastWhizz = time
            thump(gain: 0.3)
            if kind.hasSiren { siren(short: true) }
            // Each leap is the next note up, so a run of them makes a tune.
            notes([(step % 5, 1), (step % 5, 2)], .bell, gain: 0.22, length: 0.25, end: 1.3, gap: 0.08)
            step += 1
        case .rush: notes([(0, 1), (2, 1), (3, 1), (0, 2), (3, 1), (0, 2)], .bell, gain: 0.24, length: 0.3, end: 1, gap: 0.12)
        }
    }
    func play(_ event: SmashEvent) {
        switch event {
        case .cracked(let kind):
            thump(gain: 0.5)
            let glassy = kind == .window || kind == .ice
            notes([(step % 5, glassy ? 2 : 0), ((step + 2) % 5, glassy ? 2 : 0)], glassy ? .glass : .hollow, gain: 0.18, length: 0.08, end: 1.3, gap: 0.04)
            step += 1
        case .broke(let kind):
            thump(gain: 0.6)
            let glassy = kind == .window || kind == .ice
            notes([(4, 2), (2, 2), (3, 2), (1, 2), (0, 2)], glassy ? .glass : .hollow, gain: 0.16, length: 0.10, end: 0.9, gap: 0.05)
            notes([(0, 1), (2, 1), (4, 1), (0, 2)], .bell, gain: 0.22, length: 0.3, end: 1, gap: 0.09)
        case .party: notes([(0, 1), (2, 1), (3, 1), (0, 2), (3, 1), (0, 2)], .bell, gain: 0.24, length: 0.3, end: 1, gap: 0.12)
        }
    }
    func play(_ event: RaceEvent) {
        switch event {
        case .burst(let kind):
            thump(gain: 0.3)
            switch kind {
            case .hay: notes([(1, 2), (3, 2)], .hollow, gain: 0.13, length: 0.07, end: 1.4, gap: 0.05)
            case .leaves, .castle, .bucket: notes([(4, 2), (2, 2), (3, 2), (1, 2)], .glass, gain: 0.10, length: 0.09, end: 1.2, gap: 0.05)
            case .bin: notes([(3, 1), (1, 1), (4, 1), (2, 1)], .metallic, gain: 0.13, length: 0.10, end: 0.9, gap: 0.07)
            case .hydrant: notes([(0, 2), (2, 2), (4, 2), (1, 2), (3, 2), (4, 2)], .glass, gain: 0.14, length: 0.12, end: 1.5, gap: 0.06)
            case .cones: notes([(3, 1), (1, 1), (2, 1)], .hollow, gain: 0.18, length: 0.08, end: 1.3, gap: 0.08)
            case .tyres: notes([(0, 0), (2, 0), (0, 0)], .hollow, gain: 0.24, length: 0.09, end: 1.5, gap: 0.09)
            }
        case .jumped:
            // Whee!
            notes([(0, 1), (1, 1), (2, 1), (3, 1), (4, 1), (0, 2)], .warm, gain: 0.2, length: 0.16, end: 1.4, gap: 0.07)
        case .landed:
            // Bigger than sliding off the road.
            thump(gain: 0.65)
            notes([(0, 0), (4, 1), (3, 1), (2, 1), (1, 1), (0, 1), (0, 0)], .hollow, gain: 0.22, length: 0.14, end: 0.8, gap: 0.09)
        case .crashed(.splash):
            notes([(0, 1), (2, 1), (4, 1), (1, 2), (3, 2)], .glass, gain: 0.18, length: 0.10, end: 1.5, gap: 0.05)
        case .crashed:
            // A comic tumble, not a scary bang.
            thump(gain: 0.5)
            notes([(4, 1), (3, 1), (2, 1), (1, 1), (0, 1)], .hollow, gain: 0.2, length: 0.14, end: 0.8, gap: 0.1)
        case .returned: notes([(0, 1), (2, 1), (4, 1)], .bell, gain: 0.22, length: 0.2, end: 1, gap: 0.08)
        case .gate: notes([(0, 1), (2, 1), (3, 1), (0, 2)], .bell, gain: 0.24, length: 0.3, end: 1, gap: 0.1)
        }
    }
    /// Starts the song again, or just its first line when the music is off.
    private func jingleBells() {
        carols.play(0)
        guard !musicOn else { return }
        let tune: [(note: Int, beat: Double)] = [(4, 0), (4, 1), (4, 2), (4, 4), (4, 5), (4, 6), (4, 8), (7, 9), (0, 10), (2, 11.5), (4, 12)]
        audio.trigger(AudioEffectSpec(voices: tune.map { voice($0.note, .bell, gain: 0.26, length: 0.3, delay: $0.beat * 0.24) }))
    }
    func wipe() { notes([(4, 1), (2, 1), (0, 1)], .glass, gain: 0.2, length: 0.15, end: 1, gap: 0.07) }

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
            guard snow else {
                return ScaleVoiceSpec(scaleIndex: n.0, octave: n.1, timbre: timbre, gain: gain, pan: 0, duration: length,
                                      delay: Double(i) * gap, endRatio: end)
            }
            // The same five notes as in the other games, which go with any carol.
            return voice([0, 2, 4, 7, 9][((n.0 % 5) + 5) % 5] + 12 * n.1, timbre, gain: gain, length: length, delay: Double(i) * gap, end: end)
        }))
    }
}
