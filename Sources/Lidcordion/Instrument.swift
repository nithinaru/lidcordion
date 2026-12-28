import SwiftUI
import AppKit

// everything's laid out on a 1512x982 board and scaled to fit.
// plates are 740 tall with 24 padding, so the screen, keys, buttons and speaker all share edges
enum G {
    static let board = CGSize(width: 1512, height: 982)
    static let top = 115.0, height = 740.0, pad = 24.0
    static let leftW = 300.0, rightW = 360.0
    static let shut = 190.0, open = 780.0   // bellows width
}

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

enum Ink {
    static let bg = Color(hex: 0xFFC800), shade = Color(hex: 0xE0A800)
    static let shell = Color(hex: 0xF0EDE4), lip = Color(hex: 0xBDB8AA)
    static let ink = Color(hex: 0x1B1A17), grey = Color(hex: 0x57534B), white = Color.white
    static let lcd = Color(hex: 0xC9D6BD)
    static let orange = Color(hex: 0xFF4B14)
    static func of(_ f: Finger) -> Color {
        switch f {
        case .thumb: orange
        case .index: Color(hex: 0x1A9BFF)
        case .middle: Color(hex: 0x12B35F)
        case .ring: Color(hex: 0xFF4F9A)
        case .pinky: Color(hex: 0x8B5CFF)
        }
    }
}

// the bits that move on their own: springs, puffs, blinking
final class Motion {
    struct Puff { var x, y, vx, vy, age, life, size, spin: Double }
    private(set) var width = G.shut
    private var vel = 0.0
    private(set) var press: [Int: Double] = [:]
    private(set) var puffs: [Puff] = []
    private(set) var level = 0.0
    private(set) var idle = 0.0, time = 0.0
    private(set) var everPumped = false
    private var last: Date?
    private var nextPuff = 0.0

    // frame stats, for LIDCORDION_FPS=1
    private let log = ProcessInfo.processInfo.environment["LIDCORDION_FPS"] != nil
    private var gaps: [Double] = []
    var drawMs: [Double] = []

    func step(_ now: Date, _ m: LidModel) {
        let gap = last.map { now.timeIntervalSince($0) } ?? 0
        last = now
        if log, gap > 0 { report(gap) }
        advance(min(gap, 0.05), m)
    }

    func settle(_ m: LidModel) { for _ in 0..<90 { advance(1 / 60, m) } }

    private func advance(_ dt: Double, _ m: LidModel) {
        guard dt > 0 else { return }
        let st = m.state
        time += dt
        // a touch of bounce, so the bellows feel like cloth and not a slider
        let t = min(max((st.angle - 33) / 102, 0), 1)
        let goal = m.sensorOK == true ? G.shut + (G.open - G.shut) * t : G.shut
        for _ in 0..<2 {
            vel += ((goal - width) * 900 - vel * 46) * dt / 2
            width += vel * dt / 2
        }
        width = min(max(width, G.shut - 14), G.open + 8)

        level += (min(st.output, 1.2) - level) * (1 - exp(-dt / 0.05))
        if st.output > 0.12 { idle = 0; everPumped = true } else { idle += dt }

        for k in m.layout.notes.map(\.code) + m.layout.chords.map(\.code) {
            let goal = m.isDown(k) ? 1.0 : 0.0, v = press[k] ?? 0
            press[k] = v + (goal - v) * (1 - exp(-dt / (goal > v ? 0.012 : 0.05)))
        }

        m.film?.step(dt, air: st.output, holding: !m.held.isEmpty, notes: m.noteCount, chords: m.chordCount)

        nextPuff -= dt
        if st.output > 0.85, nextPuff <= 0, puffs.count < 18 {
            nextPuff = 0.07
            let up = Double.random(in: 0...1) < 0.7, x = Double.random(in: -0.42...0.42) * width
            puffs.append(Puff(x: x, y: up ? -1 : 1, vx: x / width * 260, vy: (up ? -1 : 1) * Double.random(in: 120...230), age: 0,
                              life: Double.random(in: 0.5...0.9), size: Double.random(in: 0.45...1), spin: Double.random(in: -0.3...0.3)))
        }
        for i in puffs.indices { puffs[i].age += dt }
        puffs.removeAll { $0.age > $0.life }
    }

    private func report(_ gap: Double) {
        gaps.append(gap)
        guard gaps.reduce(0, +) > 2 else { return }
        let s = gaps.sorted(), d = drawMs.sorted()
        print(String(format: "fps %.0f  slowest frame %.1f ms  draw avg %.2f worst %.2f ms", Double(s.count) / s.reduce(0, +), s.last! * 1000,
                     d.reduce(0, +) / Double(max(d.count, 1)), d.last ?? 0))
        fflush(stdout)
        gaps.removeAll(); drawMs.removeAll()
    }
}

struct Instrument: View {
    @ObservedObject var m: LidModel
    let motion: Motion

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas(opaque: true) { ctx, size in
                motion.step(tl.date, m)
                let t0 = DispatchTime.now().uptimeNanoseconds
                Painter(m: m, mo: motion).draw(&ctx, size)
                motion.drawMs.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
            }
        }
        .background(Ink.bg)
        .ignoresSafeArea()
    }
}

// text as cached outlines. way cheaper than laying out 40 labels every frame
enum Glyphs {
    private static var cache: [String: Path] = [:]
    private static var widths: [String: Double] = [:]
    static func width(_ s: String, _ size: Double, _ weight: NSFont.Weight = .heavy) -> Double {
        let key = "\(s)|\(size)|\(weight.rawValue)"
        if let w = widths[key] { return w }
        let w = path(s, size, weight).boundingRect.width
        widths[key] = w
        return w
    }
    static func path(_ s: String, _ size: Double, _ weight: NSFont.Weight = .heavy) -> Path {
        let key = "\(s)|\(size)|\(weight.rawValue)"
        if let p = cache[key] { return p }
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font]))
        let out = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            for i in 0..<CTRunGetGlyphCount(run) {
                var g = CGGlyph(), p = CGPoint()
                CTRunGetGlyphs(run, CFRange(location: i, length: 1), &g)
                CTRunGetPositions(run, CFRange(location: i, length: 1), &p)
                if let o = CTFontCreatePathForGlyph(f, g, nil) { out.addPath(o, transform: CGAffineTransform(translationX: p.x, y: p.y)) }
            }
        }
        // centered on x by advance, on y by cap height, so a row of labels shares a line
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        let path = Path(out).applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -w / 2, ty: font.capHeight / 2))
        cache[key] = path
        return path
    }
}

// 3x5 letters for the little screen
private let tiny: [Character: [UInt8]] = [
    "A": [2,5,7,5,5], "B": [6,5,6,5,6], "C": [3,4,4,4,3], "D": [6,5,5,5,6], "E": [7,4,6,4,7], "F": [7,4,6,4,4], "G": [3,4,5,5,3],
    "H": [5,5,7,5,5], "I": [7,2,2,2,7], "L": [4,4,4,4,7], "M": [5,7,7,5,5], "N": [7,5,5,5,5], "O": [7,5,5,5,7], "P": [7,5,7,4,4],
    "R": [6,5,6,5,5], "S": [7,4,7,1,7], "T": [7,2,2,2,2], "U": [5,5,5,5,7], "V": [5,5,5,5,2], "Y": [5,5,2,2,2], "Z": [7,1,2,4,7],
    "0": [7,5,5,5,7], "1": [2,6,2,2,7], "2": [7,1,7,4,7], "3": [7,1,3,1,7], "4": [5,5,7,1,1], "5": [7,4,7,1,7], "6": [7,4,7,5,7],
    "7": [7,1,1,1,1], "8": [7,5,7,5,7], "9": [7,5,7,1,7], "+": [0,2,7,2,0], "-": [0,0,7,0,0], "°": [7,5,7,0,0], " ": [0,0,0,0,0],
]

struct Painter {
    let m: LidModel, mo: Motion

    func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Ink.bg))
        let k = min(size.width / G.board.width, size.height / G.board.height)
        ctx.translateBy(x: (size.width - G.board.width * k) / 2, y: (size.height - G.board.height * k) / 2)
        ctx.scaleBy(x: k, y: k)
        let whole = ctx
        if m.film != nil {   // shrink toward the middle to make room
            ctx.translateBy(x: G.board.width / 2 * (1 - Painter.filmScale), y: Painter.filmTop - G.top * Painter.filmScale)
            ctx.scaleBy(x: Painter.filmScale, y: Painter.filmScale)
        }

        let total = G.leftW + mo.width + G.rightW, x0 = (G.board.width - total) / 2
        let xb = x0 + G.leftW, xr = xb + mo.width
        ctx.fill(round(x0 + 6, G.top + 40, total - 12, G.height, 40), with: .color(Ink.shade))
        puffs(ctx, xb + mo.width / 2)
        bellows(ctx, xb, xr)
        left(ctx, x0)
        right(ctx, xr)
        if let f = m.film { film(whole, f) }
    }

    func round(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous)
    }
    func dot(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
    func text(_ ctx: GraphicsContext, _ s: String, _ x: Double, _ y: Double, _ size: Double, _ c: Color, _ w: NSFont.Weight = .heavy) {
        ctx.fill(Glyphs.path(s, size, w).offsetBy(dx: x, dy: y), with: .color(c))
    }
    private func quad(_ x0: Double, _ a0: Double, _ b0: Double, _ x1: Double, _ a1: Double, _ b1: Double) -> Path {
        Path { p in
            p.move(to: CGPoint(x: x0, y: a0)); p.addLine(to: CGPoint(x: x1, y: a1))
            p.addLine(to: CGPoint(x: x1, y: b1)); p.addLine(to: CGPoint(x: x0, y: b0)); p.closeSubpath()
        }
    }

    // MARK: bellows

    private func bellows(_ ctx: GraphicsContext, _ xa: Double, _ xb: Double) {
        let n = 13, w = (xb - xa) / Double(n), t = min(max((mo.width - G.shut) / (G.open - G.shut), 0), 1)
        let mid = G.top + G.height / 2, hh = 326.0
        let d = 30 - 12 * t                        // folds poke out more when squashed
        let lit = Color(hue: 0.036, saturation: 0.92, brightness: 0.93 + 0.07 * t)
        let dark = Color(hue: 0.022, saturation: 0.95, brightness: 0.60 + 0.20 * t)
        var a = Path(), b = Path(), capA = Path(), capB = Path(), ridge = Path()
        for i in 0..<n {
            let x = xa + Double(i) * w, c = x + w / 2, e = x + w
            a.addPath(quad(x, mid - hh, mid + hh, c, mid - hh - d, mid + hh + d))
            b.addPath(quad(c, mid - hh - d, mid + hh + d, e, mid - hh, mid + hh))
            for s in [-1.0, 1.0] {   // corner caps
                capA.addPath(quad(x, mid + s * hh, mid + s * (hh - 22), c, mid + s * (hh + d), mid + s * (hh + d - 44)))
                capB.addPath(quad(c, mid + s * (hh + d), mid + s * (hh + d - 44), e, mid + s * hh, mid + s * (hh - 22)))
            }
            ridge.move(to: CGPoint(x: c, y: mid - hh - d)); ridge.addLine(to: CGPoint(x: c, y: mid + hh + d))
        }
        ctx.fill(a, with: .color(lit))
        ctx.fill(b, with: .color(dark))
        ctx.fill(capA, with: .color(Ink.shell))
        ctx.fill(capB, with: .color(Ink.lip))
        ctx.stroke(ridge, with: .color(.white.opacity(0.35)), lineWidth: 2)
    }

    private func puffs(_ ctx: GraphicsContext, _ cx: Double) {
        for p in mo.puffs {
            let q = p.age / p.life, ease = 1 - pow(1 - q, 2)
            let y = (p.y < 0 ? G.top + 20 : G.top + G.height - 20) + p.vy * ease * 0.6
            let s = p.size * (0.35 + 0.65 * ease) * (q > 0.7 ? (1 - q) / 0.3 : 1)
            let t = CGAffineTransform(translationX: cx + p.x + p.vx * ease * 0.5, y: y).rotated(by: p.spin).scaledBy(x: s, y: s)
            let c = Painter.cloud.applying(t)
            ctx.fill(c, with: .color(.white))
            ctx.stroke(c, with: .color(Ink.ink), style: StrokeStyle(lineWidth: 6, lineJoin: .round))
        }
    }
    private static let cloud = Path { p in
        p.move(to: CGPoint(x: -60, y: 24))
        p.addCurve(to: CGPoint(x: -64, y: -18), control1: CGPoint(x: -92, y: 24), control2: CGPoint(x: -96, y: -14))
        p.addCurve(to: CGPoint(x: 0, y: -36), control1: CGPoint(x: -62, y: -52), control2: CGPoint(x: -16, y: -62))
        p.addCurve(to: CGPoint(x: 58, y: -14), control1: CGPoint(x: 18, y: -60), control2: CGPoint(x: 62, y: -46))
        p.addCurve(to: CGPoint(x: 58, y: 24), control1: CGPoint(x: 92, y: -10), control2: CGPoint(x: 88, y: 26))
        p.closeSubpath()
    }

    private func plate(_ ctx: GraphicsContext, _ x: Double, _ w: Double) {
        ctx.fill(round(x, G.top + 12, w, G.height, 40), with: .color(Ink.lip))
        ctx.fill(round(x, G.top, w, G.height, 40), with: .color(Ink.shell))
    }

    // big letter = the key you press, small one = what it plays
    // a round button that sinks into its own shadow
    private func button(_ ctx: GraphicsContext, _ code: Int, _ x: Double, _ y: Double, _ r: Double, _ base: Color, _ fg: Color, _ hot: Color,
                        _ big: String, _ small: String, _ well: Color) {
        let v = mo.press[code] ?? 0, drop = r * 0.12
        ctx.fill(dot(x, y + drop, r), with: .color(well))
        let yy = y + drop * v
        ctx.fill(dot(x, yy, r), with: .color(base))
        if v > 0.01 { ctx.fill(dot(x, yy, r), with: .color(hot.opacity(v))) }
        let c = v > 0.5 ? Ink.white : fg
        text(ctx, big, x, yy - r * 0.16, r * (big.count > 2 ? 0.56 : 0.68), c)
        text(ctx, small, x, yy + r * 0.48, max(r * 0.34, 14), c.opacity(0.85), .bold)
    }

    // MARK: left plate: screen, chords, registers

    private func left(_ ctx: GraphicsContext, _ x: Double) {
        plate(ctx, x, G.leftW)
        let ix = x + G.pad, iy = G.top + G.pad, iw = G.leftW - G.pad * 2   // 252
        screen(ctx, ix, iy)

        let y0 = iy + 228, area = 388.0
        let cols = (m.layout.chords.map(\.col).max() ?? 0) + 1
        if cols == 2 {
            for c in m.layout.chords {
                button(ctx, c.code, ix + 58 + Double(c.col) * 136, y0 + 58 + Double(c.row) * 136, 58, Ink.ink, Ink.white, Ink.orange, c.label, c.name, Ink.lip)
            }
        } else {
            // stradella: every root climbs one slant
            let px = iw / 4, py = area / 5.75
            for c in m.layout.chords {
                let y = y0 + (Double(c.row) + 0.5 + (3 - Double(c.col)) * 0.25) * py
                let single = c.chord.isEmpty
                button(ctx, c.code, ix + (Double(c.col) + 0.5) * px, y, 27, single ? Ink.white : Ink.ink, single ? Ink.ink : Ink.white,
                       Ink.of(c.finger), c.label, c.name, Ink.lip)
            }
        }

        // register switches, with the dot symbols real accordions use
        let dots: [[(Double, Double)]] = [[(-6, 0), (6, 0)], [(0, -13), (0, 0), (0, 13)], [(0, 0), (0, 13)], [(0, 13)]]
        for i in 0..<4 {
            let cx = ix + 24 + Double(i) * 68, cy = iy + 644 + 24, on = m.register == i
            ctx.fill(dot(cx, cy, 24), with: .color(on ? Ink.orange : Ink.ink))
            let line = on ? Color.white.opacity(0.5) : Ink.grey
            for s in [-7.0, 7.0] { ctx.fill(Path(CGRect(x: cx - 20, y: cy + s - 0.75, width: 40, height: 1.5)), with: .color(line)) }
            for (dx, dy) in dots[i] { ctx.fill(dot(cx + dx, cy + dy, 4.2), with: .color(Ink.white)) }
        }
    }

    private func screen(_ ctx: GraphicsContext, _ x: Double, _ y: Double) {
        ctx.fill(round(x, y, 252, 200, 20), with: .color(Ink.ink))
        ctx.fill(round(x + 10, y + 10, 232, 180, 11), with: .color(Ink.lcd))
        let s = 4.0   // one fat pixel. 58 x 45 of them
        var ink = Path()
        func px(_ cx: Double, _ cy: Double, _ w: Double, _ h: Double) {
            ink.addRect(CGRect(x: x + 10 + cx.rounded() * s, y: y + 10 + cy.rounded() * s, width: w.rounded() * s, height: h.rounded() * s))
        }
        func word(_ t: String, _ cx: Int, _ cy: Int) {
            for (i, ch) in t.enumerated() { for (r, bits) in (tiny[ch] ?? tiny[" "]!).enumerated() { for b in 0..<3 where bits & (4 >> b) != 0 {
                px(Double(cx + i * 4 + b), Double(cy + r), 1, 1)
            } } }
        }
        func centered(_ t: String, _ cy: Int) { word(t, (59 - t.count * 4) / 2, cy) }

        if m.sensorOK == false || m.audioError != nil {
            for ex in [14.0, 37.0] { for i in 0..<7 { px(ex + Double(i), 6 + Double(i), 1, 1); px(ex + 6 - Double(i), 6 + Double(i), 1, 1) } }
            px(23, 20, 12, 1)
            let noSensor = m.sensorOK == false
            centered(noSensor ? "NO LID SENSOR" : "NO SOUND", 30)
            centered(noSensor ? "RETURN RETRY" : "REOPEN ME", 37)
            ctx.fill(ink, with: .color(Ink.ink))
            return
        }

        // eyes: look at the last key, blink, squint when you really go for it
        let air = mo.level, t = min(max((mo.width - G.shut) / (G.open - G.shut), 0), 1)
        let asleep = mo.everPumped && mo.idle > 12
        let blink = mo.time.truncatingRemainder(dividingBy: 3.7) < 0.12
        var look = 0.0, lookY = 0.0
        if let c = m.lastNote, m.held.contains(c), let k = m.layout.noteAt[c] { look = 2; lookY = (Double(k.row) / 7 - 0.5) * 5 }
        else if m.layout.chords.contains(where: { m.held.contains($0.code) }) { lookY = 2 }
        for (i, ex) in [14.0, 37.0].enumerated() {
            if asleep || blink { px(ex, 12, 7, 1) }
            else if air > 0.95 {   // > <
                for k in 0..<4 { let q = Double(k), xx = i == 0 ? ex + 1 + q : ex + 5 - q; px(xx, 6 + q, 2, 1); px(xx, 12 - q, 2, 1) }
            } else { px(ex - 1 + look, 5 + lookY, 8, 8) }
        }
        // the mouth is a tiny bellows: wide when open, tall when loud
        let w = (8 + 26 * t).rounded(), h = (1 + min(air, 1) * 8).rounded(), mx = ((58 - w) / 2).rounded()
        px(mx, 22 - (h / 2).rounded(.down), w, h)
        ctx.fill(ink, with: .color(Ink.ink))
        ink = Path()
        if h > 3 { var i = 2.0; while i < w - 1 { px(mx + i, 23 - (h / 2).rounded(.down), 1, h - 2); i += 3 } }
        ctx.fill(ink, with: .color(Ink.lcd))
        ink = Path()

        px(0, 33, 58, 1)
        if !mo.everPumped { centered("PUMP THE LID", 37) } else {
            word(m.layout.name + (m.octave == 0 ? "" : m.octave > 0 ? " +\(m.octave)" : " \(m.octave)"), 3, 37)
            if m.showAngle { let a = "\(m.state.rawAngle)°"; word(a, 56 - a.count * 4, 37) }
        }
        ctx.fill(ink, with: .color(Ink.ink))
    }

    // MARK: right plate: speaker, keys

    private func right(_ ctx: GraphicsContext, _ x: Double) {
        plate(ctx, x, G.rightW)
        let iy = G.top + G.pad, ih = G.height - G.pad * 2   // 692

        // speaker dots double as an air meter
        let n = 20, step = (ih - 14) / Double(n - 1)
        for i in 0..<n {
            let on = Double(n - i) / Double(n) <= min(mo.level, 1)
            for c in 0..<2 { ctx.fill(dot(x + G.pad + 7 + Double(c) * 22, iy + 7 + Double(i) * step, 7), with: .color(on ? Ink.orange : Ink.ink)) }
        }

        let kx = x + G.pad + 60, kw = G.rightW - G.pad * 2 - 60   // 252, same as the screen
        ctx.fill(round(kx, iy, kw, ih, 20), with: .color(Ink.ink))
        if m.layout.piano { piano(ctx, kx + 6, iy + 6, kw - 12, ih - 12) } else { grid(ctx, kx + 8, iy + 8, kw - 16, ih - 16) }
    }

    private func piano(_ ctx: GraphicsContext, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        let kh = h / 8
        for k in m.layout.notes where k.col == 0 {
            let v = mo.press[k.code] ?? 0, yy = y + Double(k.row) * kh + 2, hot = Ink.of(k.finger)
            let r = round(x, yy, w - 8 * v, kh - 4, 14)
            ctx.fill(r, with: .color(Ink.white))
            if v > 0.01 { ctx.fill(r, with: .color(hot.opacity(v))) }
            let c = v > 0.5 ? Ink.white : Ink.ink, lx = x + w - 38 - 8 * v
            text(ctx, k.label, lx, yy + kh / 2 - 2, 34, c)
            if v < 0.5 { ctx.fill(dot(x + w - 76, yy + kh / 2 - 2, 5), with: .color(hot)) }   // whose finger it is
        }
        for k in m.layout.notes where k.col == 1 {
            let v = mo.press[k.code] ?? 0, yy = y + Double(k.row + 1) * kh - 25, hot = Ink.of(k.finger)
            let r = round(x, yy, 138 - 8 * v, 50, 13)
            ctx.fill(r, with: .color(Ink.ink))
            if v > 0.01 { ctx.fill(r, with: .color(hot.opacity(v))) }
            text(ctx, k.label, x + 104 - 8 * v, yy + 25, 24, Ink.white)
            if v < 0.5 { ctx.fill(dot(x + 72, yy + 25, 5), with: .color(hot)) }
        }
    }

    private func grid(_ ctx: GraphicsContext, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        let rows = (m.layout.notes.map(\.row).max() ?? 0) + 1
        let px = w / 3, py = h / (Double(rows) + 2.0 / 3), r = min(px, py) / 2 - 4
        for k in m.layout.notes {
            let cx = x + (Double(k.col) + 0.5) * px, cy = y + (Double(k.row) + 0.5 + Double(2 - k.col) / 3) * py - 2
            button(ctx, k.code, cx, cy, r, k.sharp ? Ink.grey : Ink.white, k.sharp ? Ink.white : Ink.ink, Ink.of(k.finger),
                   k.label, Painter.names[k.midi % 12], .black)
        }
    }
    private static let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
}

// Lidcordion --shot out.png <pose>, so the look can be checked without a window
enum Shot {
    @MainActor static func run(_ path: String, _ pose: String) -> Bool {
        let m = LidModel(), mo = Motion()
        switch pose {
        case "shut": m.pose(layout: 0, angle: 33, air: 0.5, down: ["G"], chord: "B")
        case "open": m.pose(layout: 0, angle: 135, air: 0.5, down: ["K", ";"], chord: "V")
        case "loud": m.pose(layout: 0, angle: 80, air: 1.3, down: ["J", "L", "T"], chord: "C")
        case "duet": m.pose(layout: 1, angle: 100, air: 0.6, down: ["K", "L"], chord: "E")
        case "buttons": m.pose(layout: 2, angle: 100, air: 0.6, down: ["Y", "U"], chord: "V")
        case "cminor": m.pose(layout: 3, angle: 100, air: 0.6, down: ["K"], chord: "V")
        case "idle": m.pose(layout: 0, angle: 110, air: 0, down: [], chord: nil)
        case "film1": m.pose(layout: 0, angle: 104, air: 0, down: ["J"], chord: nil); m.poseFilm(0)
        case "film2": m.pose(layout: 0, angle: 128, air: 0.6, down: ["J"], chord: nil); m.poseFilm(1)
        case "film3": m.pose(layout: 0, angle: 88, air: 0.45, down: ["H", "K"], chord: nil); m.poseFilm(2)
        case "film4": m.pose(layout: 0, angle: 96, air: 0.8, down: ["H"], chord: "V"); m.poseFilm(3)
        case "film5": m.pose(layout: 1, angle: 135, air: 1.2, down: ["K", "L"], chord: "E"); m.poseFilm(4)
        case "nosensor": m.pose(layout: 0, angle: 110, air: 0, down: [], chord: nil, sensor: false)
        default: m.pose(layout: 0, angle: 105, air: 0.7, down: ["H", "K"], chord: "V")
        }
        mo.settle(m)
        let r = ImageRenderer(content: Canvas { c, s in Painter(m: m, mo: mo).draw(&c, s) }.frame(width: 1512, height: 982))
        r.scale = 1
        guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
