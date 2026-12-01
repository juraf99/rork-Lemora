import SwiftUI

/// The streak celebration, shown over the app on the swipe that completes the day:
/// one big flame grows out of the bottom-left corner and takes the whole screen, Zesty appears in its heart,
/// then the fire condenses into the streak flame and yesterday's count rolls to today's.
/// Ported from the approved motion design (Motion Design/Lemora Streak Animation, screen 6): it is laid out in a
/// 402 x 874 point frame scaled to the screen, and every beat lives in `Beat` so sound and picture stay together.
struct StreakCelebrationView: View {
    let model: StreakCelebration
    var onDone: () -> Void

    @State private var start = Date.distantFuture
    @State private var haptics: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // ---------------------------------------------------------------- every beat: (start, duration) in seconds
    enum Beat {
        static let ignite = (0.05, 0.4), grow = (0.22, 2.0), pop = (1.55, 0.5), condense = (2.25, 0.85)
        static let numIn = (3.05, 0.3), roll = (3.45, 0.45), label = (3.65, 0.4), days = (3.9, 0.05), track = (3.98, 0.25)
        static let fill = (4.2, 0.75), knob = (4.96, 0.35), button = (5.3, 0.35)
        static let end = 6.6
    }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { tl in
                let t = reduceMotion ? Beat.end : max(0, tl.date.timeIntervalSince(start))
                ZStack(alignment: .bottom) {
                    Canvas { ctx, size in draw(ctx, size: size, t: t) }
                        .allowsHitTesting(t >= Self.covered)
                    Button(lemoraText("Continue", fr: "Continuer", es: "Continuar")) { finish() }
                        .buttonStyle(StreakButtonStyle())
                        .padding(.horizontal, 24)
                        .padding(.bottom, max(24, geo.safeAreaInsets.bottom + 8))
                        .opacity(clamp(p(t, Beat.button) * 1.8))
                        .offset(y: (1 - outBack(p(t, Beat.button), 1.6)) * 40)
                        .allowsHitTesting(t >= Beat.button.0)
                }
            }
        }
        .ignoresSafeArea()
        .onAppear(perform: begin)
        .onDisappear { StreakSounds.shared.stop(); haptics?.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(model.to == 1 ? lemoraText("1 day streak", fr: "1 jour de série", es: "1 día de racha")
                                 : lemoraText("\(model.to) day streak", fr: "\(model.to) jours de série", es: "\(model.to) días de racha")))
    }

    private func begin() {
        let lead = StreakSounds.shared.play(reduceMotion ? [("streak_knob", 0)] : soundCues())
        start = Date().addingTimeInterval(lead)
        haptics = StreakHaptics.play(reduceMotion ? [(0.05, .success)] : [
            (Self.covered, .heavy), (Beat.pop.0 + 0.1, .medium), (Beat.condense.0 + Beat.condense.1, .soft),
            (Beat.roll.0 + 0.27, .light), (Beat.knob.0 + 0.02, .success),
        ])
    }

    private func finish() {
        StreakSounds.shared.stop(); haptics?.cancel()
        onDone()
    }

    // ---------------------------------------------------------------- sound: the fire intro, then the roll, one note per day, the knob
    private func soundCues() -> [(name: String, at: TimeInterval)] {
        var cues: [(String, TimeInterval)] = [("streak_fire_intro", 0)]
        let hit = 0.25   // every one-shot lands its hit 0.25 s into the file
        cues.append(("streak_tick", Beat.numIn.0 - hit))
        cues.append(("streak_swish_up", Beat.roll.0 + 0.22 * Beat.roll.1 - hit))
        cues.append(("streak_note_g5", Beat.roll.0 + (0.22 + 0.78 * 0.5) * Beat.roll.1 - hit))
        let notes = ["streak_note_c5", "streak_note_d5", "streak_note_e5", "streak_note_g5", "streak_note_a5", "streak_note_c6"]
        let start = Lower.x0 + 8, end = Lower.x0 + Lower.col * (CGFloat(model.todayIndex) + 0.5)
        for i in 0..<min(model.todayIndex, notes.count) where end > start {   // the bar passes each day before today
            let v = Double((Lower.x0 + Lower.col * (CGFloat(i) + 0.5) - start) / (end - start))
            cues.append((notes[i], Beat.fill.0 + invInOutCubic(v) * Beat.fill.1 - hit))
        }
        cues.append(("streak_knob", Beat.knob.0 - hit))
        cues.append(("streak_pop", Beat.button.0 + 0.12 - hit))
        return cues.map { (name: $0.0, at: $0.1) }
    }

    // ---------------------------------------------------------------- the picture
    private static let W: CGFloat = 402, H: CGFloat = 874

    private func draw(_ base: GraphicsContext, size: CGSize, t: Double) {
        let k = min(size.width / Self.W, size.height / Self.H)
        var ctx = base
        ctx.translateBy(x: (size.width - Self.W * k) / 2, y: (size.height - Self.H * k) / 2)
        ctx.scaleBy(x: k, y: k)
        let kc = inOutCubic(p(t, Beat.condense))
        if t >= Self.covered + 0.05 {   // once the flame has the whole screen, its outer layer is the background
            base.fill(Path(CGRect(origin: .zero, size: size)), with: .color(mix(0xFF6A00, 0xFFA62B, kc)))
        }
        spark(ctx, t: t)
        bigFlame(ctx, t: t, kc: kc)
        if kc > 0.82 {   // the exact streak flame takes over
            var c = ctx; c.opacity = clamp((kc - 0.82) / 0.18)
            c.fill(Path(ellipseIn: CGRect(x: 201 - 68.4, y: 138 + 190 - 12.35, width: 136.8, height: 24.7)), with: .color(Color(hex: 0xFFBD52)))
            c.fill(StreakArt.flamePath(cx: 201, top: 138, s: 190, time: t), with: .color(StreakArt.pale))
            c.fill(StreakArt.flamePath(cx: 201 + 3.8, top: 138 + 57, s: 129.2, time: t * 1.13 + 0.37, amp: 1.25), with: .color(StreakArt.paler))
        }
        zesty(ctx, t: t, kc: kc)
        if kc >= 1 {   // the ember drifting off the flame
            let ph = frac((t - 0.2) / 1.7)
            var c = ctx; c.opacity = sin(.pi * ph) * clamp((t - Beat.condense.0 - Beat.condense.1) * 3)
            c.fill(StreakArt.dropletPath(x: 201 + 190 * (0.06 - 0.25 * ph), y: 138 + 190 * (0.04 - 0.17 * outCubic(ph)), r: 190 * (0.042 - 0.018 * ph)),
                   with: .color(StreakArt.orange))
        }
        lower(ctx, t: t)
    }

    private func spark(_ ctx: GraphicsContext, t: Double) {
        let ki = p(t, Beat.ignite)
        guard ki > 0 && ki < 1 else { return }
        let a = sin(.pi * ki), r = outBack(ki, 2)
        var c = ctx; c.opacity = a * 0.5
        c.fill(Path(ellipseIn: CGRect(x: 14 - 44 * r, y: 860 - 44 * r, width: 88 * r, height: 88 * r)), with: .color(Color(hex: 0xFFC800)))
        c.opacity = a
        c.fill(sparkle(x: 16, y: 858, r: 36 * r, rot: ki * 1.5), with: .color(Color(hex: 0xFF8A00)))
        c.fill(sparkle(x: 16, y: 858, r: 20 * r, rot: ki * 1.5 + 0.4), with: .color(Color(hex: 0xFFF6C8)))
    }

    // One big flame: four nested layers whose edges carry soft bumps travelling up, so it keeps licking smoothly.
    // End layout: (base x, base y, half width, height, colour, seed, lick speed); the outer one covers the screen.
    private static let big: [(CGFloat, CGFloat, CGFloat, CGFloat, UInt32, Double, Double)] = [
        (201, 1150, 600, 2300, 0xFF6A00, 0.0, 0.5), (201, 905, 290, 1120, 0xFF9600, 1.3, 0.62),
        (204, 772, 205, 760, 0xFFC800, 2.6, 0.75), (207, 642, 142, 480, 0xFFEFA0, 3.9, 0.9),
    ]
    // Where the inner layers land in the streak flame: (x, base y, half width, height, colour).
    private static let icon: [(CGFloat, CGFloat, CGFloat, CGFloat, UInt32)?] = [
        nil, (201, 324, 72, 182, 0xFFA62B), (201, 324, 72, 182, 0xFFE15E), (204.8, 321.6, 49, 124, 0xFFF3B8),
    ]

    private struct Layer { var kl: Double; var x: CGFloat; var y: CGFloat; var rot: Double; var r: CGFloat; var h: CGFloat }

    /// Layer `l` at growth `k` (0...1): it starts as a small flame leaning out of the bottom-left corner,
    /// grows fast while small and slowly while it takes the screen, then straightens up. Inner layers follow a beat behind.
    private static func layer(_ l: Int, _ k: Double) -> Layer {
        let (bx, by, r1, h1, _, _, _) = big[l]
        let kl = clamp((k - Double(l) * 0.06) / 0.82), e = inOutCubic(kl)
        let sc = exp(lerp(log(0.045 * (1 - Double(l) * 0.12)), 0, outCubic(kl)))
        return Layer(kl: kl, x: CGFloat(lerp(12 + Double(l) * 2, Double(bx), outCubic(kl))), y: CGFloat(lerp(888, Double(by), e)),
                     rot: lerp(38, 0, e) * .pi / 180, r: r1 * CGFloat(sc), h: h1 * CGFloat(sc))
    }

    /// The first moment the outer layer covers all four corners of the screen.
    static let covered: Double = {
        var k = 0.0
        while k <= 1.0001 {
            let L = layer(0, k), c = cos(-L.rot), s = sin(-L.rot)
            let ok = [(0.0, 0.0), (402.0, 0.0), (0.0, 874.0), (402.0, 874.0)].allSatisfy { (x, y) in
                let dx = x - Double(L.x), dy = y - Double(L.y), lx = dx * c - dy * s, ly = dx * s + dy * c, v = -ly / Double(L.h)
                return v >= 0 && v <= 1 && abs(lx) <= Double(L.r) * profile(v) * 0.97
            }
            if ok { return Beat.grow.0 + k * Beat.grow.1 }
            k += 0.005
        }
        return Beat.grow.0 + Beat.grow.1
    }()

    private func bigFlame(_ ctx: GraphicsContext, t: Double, kc: Double) {
        let kg = p(t, Beat.grow), fade = 1 - clamp((kc - 0.82) / 0.18)
        for l in 0..<Self.big.count {
            if l == 0 && t >= Self.covered + 0.05 { continue }
            let L = Self.layer(l, kg)
            if L.kl <= 0 && l > 0 { continue }
            var x = L.x, y = L.y, r = L.r, h = L.h
            var color = Color(hex: Self.big[l].4)
            if kc > 0, let target = Self.icon[l] {
                x = CGFloat(lerp(Double(x), Double(target.0), kc)); y = CGFloat(lerp(Double(y), Double(target.1), kc))
                r = CGFloat(exp(lerp(log(Double(r)), log(Double(target.2)), kc))); h = CGFloat(exp(lerp(log(Double(h)), log(Double(target.3)), kc)))
                color = mix(Self.big[l].4, target.4, kc)
            }
            var c = ctx
            c.opacity = l == 0 ? 1 : fade
            c.translateBy(x: x, y: y); c.rotate(by: .radians(L.rot))
            let seed = Self.big[l].5
            c.fill(Self.bigFlamePath(r: r, h: h, t: t + seed, seed: seed, speed: Self.big[l].6 * lerp(1, 1.6, kc)), with: .color(color))
        }
    }

    private func zesty(_ ctx: GraphicsContext, t: Double, kc: Double) {
        let kp = p(t, Beat.pop)
        guard kp > 0, let ui = StreakArt.cheering else { return }
        let w = CGFloat(lerp(205, 190 * 0.66, kc)), zx = CGFloat(lerp(201, 201 + 1.9, kc)), zb = CGFloat(lerp(578, 138 + 190 * 0.985, kc))
        let e = outBack(kp, 2.0), bump = sin(.pi * clamp(kp * 1.15)), h = w * ui.size.height / ui.size.width
        var c = ctx
        c.translateBy(x: zx, y: zb + CGFloat(sin(t * 2.6)) * w * 0.012)
        c.rotate(by: .degrees(sin(t * 1.9) * 1.3))
        c.scaleBy(x: CGFloat(e * (1 - 0.06 * bump)), y: CGFloat(e * (1 + 0.1 * bump)))
        c.draw(c.resolve(Image(uiImage: ui)), in: CGRect(x: -w / 2, y: -h, width: w, height: h))
    }

    // ---------------------------------------------------------------- the streak screen: the number, the days, the bar to today
    private enum Lower { static let x0: CGFloat = 28, width: CGFloat = 346, col: CGFloat = 346 / 7 }

    private func lower(_ ctx: GraphicsContext, t: Double) {
        rollNumber(ctx, t: t)
        fadeUp(ctx, p(t, Beat.label), 14) { c in
            text(c, model.to == 1 ? lemoraText("day streak", fr: "jour de série", es: "día de racha") : lemoraText("day streak", fr: "jours de série", es: "días de racha"),
                 x: 201, y: 612, size: 30, weight: .heavy, color: Color(hex: 0xFFF6DE))
        }
        let today = model.todayIndex, kx = Lower.x0 + Lower.col * (CGFloat(today) + 0.5)
        for (i, label) in model.dayLabels.enumerated() {
            fadeUp(ctx, p(t, (Beat.days.0 + Double(i) * Beat.days.1, 0.3)), 8) { c in
                text(c, label, x: Lower.x0 + Lower.col * (CGFloat(i) + 0.5), y: 736, size: 17, weight: .heavy, color: i == today ? .white : Color(hex: 0xFFE0A3))
            }
        }
        let ta = outCubic(p(t, Beat.track))
        guard ta > 0 else { return }
        var c = ctx; c.opacity = ta
        c.fill(Path(roundedRect: CGRect(x: Lower.x0, y: 768, width: Lower.width, height: 16), cornerRadius: 8), with: .color(Color(hex: 0xFFC458)))
        let fx = CGFloat(lerp(Double(Lower.x0 + 8), Double(kx), inOutCubic(p(t, Beat.fill))))
        c.fill(Path(roundedRect: CGRect(x: Lower.x0, y: 768, width: max(16, fx - Lower.x0), height: 16), cornerRadius: 8),
               with: .linearGradient(Gradient(colors: [Color(hex: 0xFFCF2E), Color(hex: 0xFFF2AE)]), startPoint: CGPoint(x: Lower.x0, y: 0), endPoint: CGPoint(x: max(fx, Lower.x0 + 1), y: 0)))
        let kk = p(t, Beat.knob)
        let halo = 25 + 10 * outCubic(kk) * (1 - kk)
        c.fill(Path(ellipseIn: CGRect(x: fx - halo, y: 776 - halo, width: halo * 2, height: halo * 2)), with: .color(Color(red: 1, green: 243 / 255, blue: 170 / 255).opacity(0.45 + 0.1 * sin(t * 4))))
        if kk > 0 && kk < 1 {
            let rr = 18 + 22 * outCubic(kk)
            c.stroke(Path(ellipseIn: CGRect(x: fx - rr, y: 776 - rr, width: rr * 2, height: rr * 2)), with: .color(.white.opacity(1 - kk)), lineWidth: 2.5)
        }
        c.fill(Path(ellipseIn: CGRect(x: fx - 18, y: 758, width: 36, height: 36)), with: .color(Color(hex: 0xFFF3A3)))
        if kk > 0 {
            let s = CGFloat(outBack(kk, 2.4))
            var f = c; f.translateBy(x: fx, y: 788); f.scaleBy(x: s, y: s); f.translateBy(x: -fx, y: -788)
            f.fill(StreakArt.flamePath(cx: fx, top: 763, s: 25, time: t * 1.3, amp: 0.8), with: .color(StreakArt.orange))
        }
    }

    /// Yesterday's number rises in, then rolls up and out as today's rolls in from below with a little overshoot.
    private func rollNumber(_ ctx: GraphicsContext, t: Double) {
        let appear = p(t, Beat.numIn), roll = p(t, Beat.roll)
        guard appear > 0 else { return }
        let size: CGFloat = 176, y: CGFloat = 560, row = size * 0.92, a = outCubic(appear), rise = CGFloat(1 - a) * 18
        var c = ctx
        c.clip(to: Path(CGRect(x: 0, y: y - size * 0.86, width: Self.W, height: size)))
        let ko = clamp(roll / 0.55), kin = clamp((roll - 0.22) / 0.78), eo = inOutCubic(ko), ei = outBack(kin, 1.5)
        if ko < 1 { var o = c; o.opacity = a * (1 - eo); number(o, "\(model.from)", y: y + rise - CGFloat(eo) * row, size: size) }
        if kin > 0 { var n = c; n.opacity = clamp(kin * 2.2); number(n, "\(model.to)", y: y + CGFloat(1 - ei) * row, size: size) }
    }

    private func number(_ ctx: GraphicsContext, _ value: String, y: CGFloat, size: CGFloat) {
        let label = Text(value).font(StreakArt.fig(size, .black)).tracking(-size * 0.02)
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFF7CC), Color(hex: 0xFFD645)], startPoint: UnitPoint(x: 0.5, y: 0.19), endPoint: UnitPoint(x: 0.5, y: 0.79)))
        ctx.draw(label, at: CGPoint(x: 201, y: y), anchor: UnitPoint(x: 0.5, y: 0.79))
    }

    private func text(_ ctx: GraphicsContext, _ value: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: Font.Weight, color: Color) {
        ctx.draw(Text(value).font(StreakArt.fig(size, weight)).foregroundStyle(color), at: CGPoint(x: x, y: y), anchor: UnitPoint(x: 0.5, y: 0.79))
    }

    private func fadeUp(_ ctx: GraphicsContext, _ k: Double, _ dy: CGFloat, _ draw: (GraphicsContext) -> Void) {
        guard k > 0 else { return }
        var c = ctx; c.opacity = clamp(k); c.translateBy(x: 0, y: CGFloat(1 - outCubic(k)) * dy)
        draw(c)
    }

    private func sparkle(x: CGFloat, y: CGFloat, r: CGFloat, rot: Double) -> Path {
        var p = Path()
        for i in 0..<4 {
            let a = Double(i) * .pi / 2 + rot, b = a + .pi / 4
            let outer = CGPoint(x: x + CGFloat(cos(a)) * r, y: y + CGFloat(sin(a)) * r), inner = CGPoint(x: x + CGFloat(cos(b)) * r * 0.24, y: y + CGFloat(sin(b)) * r * 0.24)
            if i == 0 { p.move(to: outer) } else { p.addLine(to: outer) }
            p.addLine(to: inner)
        }
        p.closeSubpath()
        return p
    }

    // ---------------------------------------------------------------- the big flame's outline
    private static func profile(_ v: Double) -> Double {
        let b = 0.3
        if v < b { let k = v / b; return sqrt(max(0, 1 - (1 - k) * (1 - k))) }
        let k = (v - b) / (1 - b); return pow(1 - k, 1.35) * (1 + 0.3 * k * (1 - k))
    }

    /// Base at (0, 0), tip at (0, -h), half width r; the edges carry bumps that travel upwards.
    private static func bigFlamePath(r: CGFloat, h: CGFloat, t: Double, seed: Double, speed: Double) -> Path {
        let n = 80
        var left: [CGPoint] = [], right: [CGPoint] = []
        left.reserveCapacity(n + 1); right.reserveCapacity(n + 1)
        let R = Double(r), Hh = Double(h)
        for i in 0...n {
            let v = Double(i) / Double(n), y = -v * Hh, half = R * profile(v), env = sin(.pi * min(1, v * 1.1)) * R
            func lick(_ ph: Double) -> Double {
                let b1 = max(0, sin(2 * .pi * (v * 1.5 - t * speed) + ph)), b2 = max(0, sin(2 * .pi * (v * 2.6 - t * speed * 1.55) + ph * 1.4))
                return env * (0.16 * b1 * b1 + 0.07 * b2 * b2)
            }
            let sway = R * (0.09 * sin(t * 1.1 + seed) + 0.045 * sin(t * 1.9 + seed * 1.7)) * v * v
            left.append(CGPoint(x: sway - half - lick(seed * 3.1), y: y))
            right.append(CGPoint(x: sway + half + lick(seed * 3.1 + 2.3), y: y))
        }
        let pts = left + right.reversed()
        var p = Path()
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        p.move(to: mid(pts[pts.count - 1], pts[0]))
        for i in 0..<pts.count { p.addQuadCurve(to: mid(pts[i], pts[(i + 1) % pts.count]), control: pts[i]) }
        p.closeSubpath()
        return p
    }
}

// ---------------------------------------------------------------- easing and helpers
private func clamp(_ v: Double) -> Double { max(0, min(1, v)) }
private func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func frac(_ v: Double) -> Double { v - floor(v) }
private func p(_ t: Double, _ beat: (Double, Double)) -> Double { clamp((t - beat.0) / beat.1) }
private func outCubic(_ k: Double) -> Double { 1 - pow(1 - clamp(k), 3) }
private func inOutCubic(_ k: Double) -> Double { let k = clamp(k); return k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2 }
private func outBack(_ k: Double, _ s: Double = 1.70158) -> Double {
    let k = clamp(k); if k == 0 { return 0 }
    let c = s + 1; return 1 + c * pow(k - 1, 3) + s * pow(k - 1, 2)
}
private func invInOutCubic(_ v: Double) -> Double {
    var lo = 0.0, hi = 1.0
    for _ in 0..<40 { let m = (lo + hi) / 2; if inOutCubic(m) < v { lo = m } else { hi = m } }
    return (lo + hi) / 2
}
private func mix(_ a: UInt32, _ b: UInt32, _ k: Double) -> Color {
    func ch(_ c: UInt32, _ s: UInt32) -> Double { Double((c >> s) & 0xFF) / 255 }
    let k = clamp(k)
    return Color(red: lerp(ch(a, 16), ch(b, 16), k), green: lerp(ch(a, 8), ch(b, 8), k), blue: lerp(ch(a, 0), ch(b, 0), k))
}
