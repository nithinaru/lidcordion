// a layout is just data: which physical key plays what, and which finger owns it.
// keyCodes are physical (ANSI), so this works whatever language the keyboard's in

enum Finger { case thumb, index, middle, ring, pinky }

struct NoteKey {
    let code: Int
    let label: String
    let midi: Int
    let finger: Finger
    let col: Int, row: Int   // where it sits on the instrument
    var sharp: Bool { [1, 3, 6, 8, 10].contains(midi % 12) }
}

struct ChordKey {
    let code: Int
    let label: String
    let name: String
    let bass: Int?
    let chord: [Int]
    let finger: Finger
    let col: Int, row: Int
}

struct LayoutPreset {
    let name: String
    let piano: Bool     // piano keys, or rows of round buttons
    let latch: Bool     // chords stay on until the next one, for one-handed playing
    let notes: [NoteKey]
    let chords: [ChordKey]
    let noteAt: [Int: NoteKey]
    let chordAt: [Int: ChordKey]

    init(name: String, piano: Bool, latch: Bool, notes: [NoteKey], chords: [ChordKey]) {
        self.name = name; self.piano = piano; self.latch = latch; self.notes = notes; self.chords = chords
        noteAt = Dictionary(uniqueKeysWithValues: notes.map { ($0.code, $0) })
        chordAt = Dictionary(uniqueKeysWithValues: chords.map { ($0.code, $0) })
    }
}

enum Controls {   // never note keys, in any layout
    static let layout = 48, readout = 50, register = 42, stop = 49, retry = 36, escape = 53, film = 122
    static let octaveUp = 126, octaveDown = 125
}

enum Layouts {
    static let all = [solo, duet, buttons, cMinor]

    private static let codes: [Character: Int] = [
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29, "-": 27, "=": 24,
        "Q": 12, "W": 13, "E": 14, "R": 15, "T": 17, "Y": 16, "U": 32, "I": 34, "O": 31, "P": 35, "[": 33, "]": 30,
        "A": 0, "S": 1, "D": 2, "F": 3, "G": 5, "H": 4, "J": 38, "K": 40, "L": 37, ";": 41, "'": 39,
        "Z": 6, "X": 7, "C": 8, "V": 9, "B": 11, "N": 45, "M": 46, ",": 43, ".": 47, "/": 44,
    ]
    private static let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    private static func finger(_ c: Character) -> Finger {
        switch c { case "t": .thumb; case "i": .index; case "m": .middle; case "r": .ring; default: .pinky }
    }

    private static func note(_ k: Character, _ midi: Int, _ f: Character, _ col: Int, _ row: Int) -> NoteKey {
        NoteKey(code: codes[k]!, label: k == "'" ? "’" : String(k), midi: midi, finger: finger(f), col: col, row: row)
    }

    private enum Plays { case both, bass, chord }
    private static func chord(_ k: Character, _ root: Int, minor: Bool = false, _ f: Character, _ col: Int, _ row: Int, _ plays: Plays = .both) -> ChordKey {
        // chords voiced tight around E3..D#4 so they never jump about
        let tones = [0, minor ? 3 : 4, 7].map { 52 + ((root + $0) % 12 + 8) % 12 }
        return ChordKey(code: codes[k]!, label: String(k), name: names[root] + (minor ? "m" : ""),
                        bass: plays == .chord ? nil : 36 + root, chord: plays == .bass ? [] : tones,
                        finger: finger(f), col: col, row: row)
    }

    // button accordion: a step along a row is 3 semitones, a step across rows is 1
    private static func rows(_ rows: [(String, String)]) -> [NoteKey] {
        rows.enumerated().flatMap { c, r in
            zip(r.0, r.1).enumerated().map { i, kf in note(kf.0, 60 + i * 3 + c, kf.1, c, i) }
        }
    }

    private static let thumbChords = [
        chord("C", 5, "t", 0, 0), chord("V", 0, "t", 0, 1), chord("B", 7, "t", 0, 2),
        chord("N", 2, minor: true, "t", 1, 0), chord("M", 9, minor: true, "t", 1, 1), chord(",", 4, minor: true, "t", 1, 2),
    ]

    // one hand pumps, the other plays. row = white key it sits on (or just after, for sharps)
    static let solo = LayoutPreset(name: "SOLO", piano: true, latch: true, notes: [
        note("F", 60, "i", 0, 0), note("G", 62, "i", 0, 1), note("H", 64, "m", 0, 2), note("J", 65, "m", 0, 3),
        note("K", 67, "r", 0, 4), note("L", 69, "r", 0, 5), note(";", 71, "p", 0, 6), note("'", 72, "p", 0, 7),
        note("T", 61, "i", 1, 0), note("Y", 63, "i", 1, 1), note("I", 66, "m", 1, 3), note("O", 68, "r", 1, 4), note("P", 70, "p", 1, 5),
    ], chords: thumbChords)

    // solo keys with chords for C minor tunes. shift + B = G7
    static let cMinor = LayoutPreset(name: "C MINOR", piano: true, latch: true, notes: solo.notes, chords: [
        chord("C", 5, minor: true, "t", 0, 0), chord("V", 0, minor: true, "t", 0, 1), chord("B", 7, "t", 0, 2),
        chord("N", 2, minor: true, "t", 1, 0), chord("M", 3, "t", 1, 1), chord(",", 10, "t", 1, 2),
    ])

    // a friend pumps. left hand is stradella: every root is one slant, like Z S E 4 for C
    static let duet = LayoutPreset(name: "DUET", piano: false, latch: false,
        notes: rows([("NM,./", "iimrp"), ("JKL;'", "imrpp"), ("IOP[]", "mrppp")]),
        chords: {
            let roots = [5, 0, 7, 2, 9]
            var out: [ChordKey] = []
            for (i, k) in "ZXCV".enumerated() { out.append(chord(k, (roots[i + 1] + 4) % 12, Array("prmi")[i], 0, i + 1, .bass)) }
            for (i, k) in "ASDFG".enumerated() { out.append(chord(k, roots[i], Array("prmii")[i], 1, i, .bass)) }
            for (i, k) in "WERTY".enumerated() { out.append(chord(k, roots[i], Array("rmiii")[i], 2, i, .chord)) }
            for (i, k) in "34567".enumerated() { out.append(chord(k, roots[i], minor: true, Array("rmiii")[i], 3, i, .chord)) }
            return out
        }())

    static let buttons = LayoutPreset(name: "BUTTONS", piano: false, latch: true,
        notes: rows([("FGHJKL;'", "iiimrrpp"), ("TYUIOP[]", "iimmrppp"), ("67890-=", "iimmrpp")]),
        chords: thumbChords)
}
