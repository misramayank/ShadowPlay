import Foundation

public struct CarolNote: Sendable, Equatable {
    public enum Part: Sendable { case tune, bass, bell }
    public var part: Part
    /// Above the key note. Negative is below it.
    public var semitone: Int
    public var seconds: Double
    /// From now until it should sound.
    public var delay: Double
}

/// Plays traditional carols one after another, for ever.
public struct Carols: Sendable {
    public struct Song: Sendable {
        public var name: String
        /// Beats a minute.
        var tempo: Double
        var beatsInBar: Int
        /// Beats before the first full bar.
        var pickup = 0.0
        /// Semitones above the key note, and length in beats.
        var tune: [(Int, Double)]
        var beats: Double { tune.reduce(0) { $0 + $1.1 } }
    }

    public static let songs: [Song] = [jingleBells, deckTheHalls, weWishYou, silentNight]

    public private(set) var current = 0
    private var beat = 0.0

    public init() {}

    public mutating func play(_ song: Int) { current = song; beat = 0 }

    /// Moves on by `dt` seconds and returns the notes that start in that time.
    public mutating func advance(_ dt: Double) -> [CarolNote] {
        let song = Self.songs[current], perBeat = 60 / song.tempo
        let from = beat, to = beat + dt / perBeat
        beat = to
        var notes: [CarolNote] = []
        func add(_ part: CarolNote.Part, _ semitone: Int, at: Double, beats: Double) {
            guard at >= from, at < to else { return }
            notes.append(CarolNote(part: part, semitone: semitone, seconds: beats * perBeat, delay: (at - from) * perBeat))
        }
        var at = 0.0
        for (semitone, length) in song.tune {
            add(.tune, semitone, at: at, beats: length)
            let inBar = (at - song.pickup) / Double(song.beatsInBar)
            if at >= song.pickup, abs(inBar - inBar.rounded()) < 0.001 {
                add(.bass, Self.bass(under: semitone), at: at, beats: Double(song.beatsInBar))
            }
            at += length
        }
        for b in 0..<Int(song.beats) { add(.bell, 0, at: Double(b), beats: 0.2) }
        // A short rest, then the next song.
        if to >= song.beats + 2 { play((current + 1) % Self.songs.count) }
        return notes
    }

    /// The root of a simple chord that holds the note.
    static func bass(under semitone: Int) -> Int {
        switch ((semitone % 12) + 12) % 12 {
        case 2, 6, 11: 7
        case 5, 9: 5
        default: 0
        }
    }

    // C is 0, so G below is -5 and G above is 7.
    private static let jingleFirst: [(Int, Double)] = [
        (4, 1), (4, 1), (4, 2), (4, 1), (4, 1), (4, 2), (4, 1), (7, 1), (0, 1.5), (2, 0.5), (4, 4),
        (5, 1), (5, 1), (5, 1.5), (5, 0.5), (5, 1), (4, 1), (4, 1), (4, 0.5), (4, 0.5)
    ]
    static let jingleBells = Song(name: "Jingle Bells", tempo: 184, beatsInBar: 4, tune:
        jingleFirst + [(4, 1), (2, 1), (2, 1), (4, 1), (2, 2), (7, 2)] + jingleFirst + [(7, 1), (7, 1), (5, 1), (2, 1), (0, 4)])

    private static let deckLine: [(Int, Double)] = [
        (7, 1.5), (5, 0.5), (4, 1), (2, 1), (0, 1), (2, 1), (4, 1), (0, 1),
        (2, 0.5), (4, 0.5), (5, 0.5), (2, 0.5), (4, 1.5), (2, 0.5), (0, 1), (-1, 1), (0, 2)
    ]
    static let deckTheHalls = Song(name: "Deck the Halls", tempo: 144, beatsInBar: 4, tune:
        deckLine + deckLine
        + [(2, 1.5), (4, 0.5), (5, 1), (2, 1), (4, 1.5), (5, 0.5), (7, 1), (2, 1),
           (4, 0.5), (6, 0.5), (7, 1), (9, 0.5), (11, 0.5), (12, 1), (11, 1), (9, 1), (7, 2)]
        + [(7, 1.5), (5, 0.5), (4, 1), (2, 1), (0, 1), (2, 1), (4, 1), (0, 1),
           (9, 0.5), (9, 0.5), (9, 0.5), (9, 0.5), (7, 1.5), (5, 0.5), (4, 1), (2, 1), (0, 2)])

    private static let wishLine: [(Int, Double)] = [
        (-5, 1), (0, 1), (0, 0.5), (2, 0.5), (0, 0.5), (-1, 0.5), (-3, 1), (-3, 1), (-3, 1),
        (2, 1), (2, 0.5), (4, 0.5), (2, 0.5), (0, 0.5), (-1, 1), (-5, 1), (-5, 1),
        (4, 1), (4, 0.5), (5, 0.5), (4, 0.5), (2, 0.5), (0, 1), (-3, 1), (-5, 0.5), (-5, 0.5),
        (-3, 1), (2, 1), (-1, 1), (0, 2)
    ]
    static let weWishYou = Song(name: "We Wish You a Merry Christmas", tempo: 150, beatsInBar: 3, pickup: 1, tune:
        wishLine
        + [(-5, 1), (0, 1), (0, 1), (0, 1), (-1, 2), (-1, 1), (0, 1), (-1, 1), (-3, 1), (-5, 2), (2, 1),
           (4, 1), (2, 1), (0, 1), (7, 1), (-5, 1), (-5, 0.5), (-5, 0.5), (-3, 1), (2, 1), (-1, 1), (0, 2)]
        + wishLine + [(0, 1)])

    static let silentNight = Song(name: "Silent Night", tempo: 104, beatsInBar: 3, tune: [
        (7, 1.5), (9, 0.5), (7, 1), (4, 3), (7, 1.5), (9, 0.5), (7, 1), (4, 3),
        (14, 2), (14, 1), (11, 3), (12, 2), (12, 1), (7, 3),
        (9, 2), (9, 1), (12, 1.5), (11, 0.5), (9, 1), (7, 1.5), (9, 0.5), (7, 1), (4, 3),
        (9, 2), (9, 1), (12, 1.5), (11, 0.5), (9, 1), (7, 1.5), (9, 0.5), (7, 1), (4, 3),
        (14, 2), (14, 1), (17, 1.5), (14, 0.5), (11, 1), (12, 3), (16, 3),
        (12, 1), (7, 1), (4, 1), (7, 1.5), (5, 0.5), (2, 1), (0, 3)
    ])
}
