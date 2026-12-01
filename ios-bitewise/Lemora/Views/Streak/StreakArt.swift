import SwiftUI

/// The look of the streak, shared by the celebration, the streak page, the Profile card and the Discover pill:
/// a flat flame (our own shape: a left lick and a tall tip), Zesty in its heart, and the streak colours.
enum StreakArt {
    static let orange = Color(hex: 0xFF9600)
    static let orangeDeep = Color(hex: 0xE87C00)
    static let orangeLit = Color(hex: 0xFFA62B)
    static let yellow = Color(hex: 0xFFC800)
    static let pale = Color(hex: 0xFFE15E)
    static let paler = Color(hex: 0xFFF3B8)
    static let cream = Color(hex: 0xFAF6EE)
    static let future = Color(hex: 0xF1ECE3)
    static let track = Color(hex: 0xECE5D9)
    static let ash = Color(hex: 0xEBDDC8)          // the unlit flame (today not done yet)
    static let ashIn = Color(hex: 0xF7EFE3)
    static let ashShadow = Color(hex: 0xEFE2CF)
    static let sub = Color(hex: 0x6E6A63)
    static let soft = Color(hex: 0x9A968E)
    static let litTop = Color(hex: 0xFFB443)
    static let litBottom = Color(hex: 0xFF9A1F)
    static let unlitTop = Color(hex: 0xFFF4E2)
    static let unlitBottom = Color(hex: 0xFFE9CC)

    static let cheeringImage = "zesty_cheering_clean"
    static let waitingImage = "zesty_impatient"

    /// Figtree at a fixed size, for drawings laid out in points.
    static func fig(_ size: CGFloat, _ weight: Font.Weight) -> Font { .custom(LemoraFont.name(for: weight), fixedSize: size) }

    /// The flame in a unit box (y down): a start point, then cubic segments (control 1, control 2, end).
    static let flame: [[CGFloat]] = [
        [0.50, 0.98], [0.27, 0.98, 0.12, 0.82, 0.12, 0.62], [0.12, 0.46, 0.21, 0.35, 0.30, 0.25], [0.31, 0.37, 0.36, 0.44, 0.42, 0.46],
        [0.40, 0.29, 0.48, 0.12, 0.59, 0.02], [0.63, 0.20, 0.88, 0.34, 0.88, 0.62], [0.88, 0.82, 0.73, 0.98, 0.50, 0.98],
    ]

    /// The flame `s` tall, centred on `cx`, its top at `top`. With a time, the tip sways, the left lick bobs and the sides breathe.
    static func flamePath(cx: CGFloat, top: CGFloat, s: CGFloat, time: Double? = nil, amp: CGFloat = 1) -> Path {
        var f = flame
        if let t = time, amp > 0 {
            func w(_ freq: Double, _ ph: Double) -> CGFloat { CGFloat(sin(t * freq + ph)) }
            let tx = (0.032 * w(5.1, 0) + 0.014 * w(9.3, 1.3)) * amp, ty = 0.022 * w(6.7, 0.7) * amp
            f[4][4] += tx; f[4][5] += ty; f[4][2] += tx * 0.6; f[4][3] += ty * 0.5; f[5][0] += tx * 0.5
            let lx = 0.02 * w(7.3, 2.1) * amp, ly = 0.032 * w(5.9, 0.4) * amp
            f[2][4] += lx; f[2][5] += ly; f[2][2] += lx * 0.6; f[2][3] += ly * 0.5; f[3][0] += lx * 0.6; f[3][1] += ly * 0.5
            let br = 0.012 * w(4.2, 0.9) * amp
            f[1][2] -= br; f[1][4] -= br; f[2][0] -= br; f[5][2] += br; f[5][4] += br; f[6][0] += br
        }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: cx + (x - 0.5) * s, y: top + y * s) }
        var p = Path()
        p.move(to: pt(f[0][0], f[0][1]))
        for d in f.dropFirst() { p.addCurve(to: pt(d[4], d[5]), control1: pt(d[0], d[1]), control2: pt(d[2], d[3])) }
        p.closeSubpath()
        return p
    }

    /// The little ember that floats off the flame.
    static func dropletPath(x: CGFloat, y: CGFloat, r: CGFloat) -> Path {
        var p = Path(), k: CGFloat = 0.5523, cy = y + r * 0.1
        p.move(to: CGPoint(x: x + r * 0.9, y: y - r * 1.9))
        p.addCurve(to: CGPoint(x: x + r, y: cy), control1: CGPoint(x: x + r * 0.7, y: y - r * 0.9), control2: CGPoint(x: x + r, y: y - r * 0.4))
        p.addCurve(to: CGPoint(x: x, y: cy + r), control1: CGPoint(x: x + r, y: cy + r * k), control2: CGPoint(x: x + r * k, y: cy + r))
        p.addCurve(to: CGPoint(x: x - r, y: cy), control1: CGPoint(x: x - r * k, y: cy + r), control2: CGPoint(x: x - r, y: cy + r * k))
        p.addCurve(to: CGPoint(x: x + r * 0.9, y: y - r * 1.9), control1: CGPoint(x: x - r, y: y - r * 0.8), control2: CGPoint(x: x + r * 0.2, y: y - r * 1.3))
        p.closeSubpath()
        return p
    }

    /// A tick mark, `k` (0...1) of the way drawn.
    static func checkPath(x: CGFloat, y: CGFloat, s: CGFloat = 1, k: CGFloat = 1) -> Path {
        let p0 = CGPoint(x: x - 6 * s, y: y + 0.5 * s), p1 = CGPoint(x: x - 1.8 * s, y: y + 4.6 * s), p2 = CGPoint(x: x + 6.2 * s, y: y - 4.4 * s)
        let l1 = hypot(p1.x - p0.x, p1.y - p0.y), l2 = hypot(p2.x - p1.x, p2.y - p1.y), d = (l1 + l2) * max(0, min(1, k))
        var p = Path(); p.move(to: p0)
        if d <= l1 { p.addLine(to: CGPoint(x: p0.x + (p1.x - p0.x) * d / l1, y: p0.y + (p1.y - p0.y) * d / l1)) }
        else { p.addLine(to: p1); let u = (d - l1) / l2; p.addLine(to: CGPoint(x: p1.x + (p2.x - p1.x) * u, y: p1.y + (p2.y - p1.y) * u)) }
        return p
    }

    static var cheering: UIImage? { UIImage(named: cheeringImage) }
    static var waiting: UIImage? { UIImage(named: waitingImage) }

    /// Zesty in the heart of the flame, drawn in `ctx` with the flame's top at `top` and `s` tall.
    static func drawFlameZesty(_ ctx: GraphicsContext, cx: CGFloat, top: CGFloat, s: CGFloat, lit: Bool, shadow: Bool, ember: Bool, time: Double?) {
        if shadow {
            ctx.fill(Path(ellipseIn: CGRect(x: cx - s * 0.36, y: top + s - s * 0.065, width: s * 0.72, height: s * 0.13)), with: .color(lit ? Color(hex: 0xFFC062) : ashShadow))
        }
        ctx.fill(flamePath(cx: cx, top: top, s: s, time: time), with: .color(lit ? pale : ash))
        ctx.fill(flamePath(cx: cx + s * 0.02, top: top + s * 0.3, s: s * 0.68, time: time.map { $0 * 1.13 + 0.37 }, amp: 1.25), with: .color(lit ? paler : ashIn))
        if let ui = lit ? cheering : waiting {
            let zw = s * (lit ? 0.66 : 0.56), zh = zw * ui.size.height / ui.size.width
            ctx.draw(ctx.resolve(Image(uiImage: ui)), in: CGRect(x: cx - zw / 2 + s * 0.01, y: top + s * 0.985 - zh, width: zw, height: zh))
        }
        if ember && lit, let t = time {   // an ember leaves the tip, drifts up and fades, again and again
            let ph = (t - 0.2) / 1.7 - floor((t - 0.2) / 1.7)
            var c = ctx; c.opacity = sin(.pi * ph)
            let e = 1 - pow(1 - ph, 3)
            c.fill(dropletPath(x: cx + s * (0.06 - 0.25 * ph), y: top + s * (0.04 - 0.17 * e), r: s * (0.042 - 0.018 * ph)), with: .color(orange))
        }
    }
}

/// Zesty in the heart of the flame: lit (today is done, he cheers) or unlit (not yet, he waits). `size` is the flame's height.
struct FlameZestyView: View {
    var size: CGFloat
    var lit: Bool
    var shadow = true
    var ember = false
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if animated && !reduceMotion {
                TimelineView(.animation) { tl in canvas(tl.date.timeIntervalSinceReferenceDate) }
            } else {
                canvas(nil)
            }
        }
        .frame(width: size * 0.8, height: size * 1.16)
        .accessibilityHidden(true)
    }

    private func canvas(_ time: Double?) -> some View {
        Canvas { ctx, box in
            StreakArt.drawFlameZesty(ctx, cx: box.width / 2, top: size * 0.09, s: size, lit: lit, shadow: shadow, ember: ember, time: time)
        }
    }
}

/// The small flame for the pill, the level chip and the knob: orange when lit, warm grey when not.
struct FlameGlyph: View {
    var size: CGFloat
    var lit = true
    var outer: Color? = nil
    var inner: Color? = nil

    var body: some View {
        Canvas { ctx, box in
            let cx = box.width / 2
            ctx.fill(StreakArt.flamePath(cx: cx, top: 0, s: size), with: .color(outer ?? (lit ? StreakArt.orange : Color(hex: 0xCFC7BA))))
            ctx.fill(StreakArt.flamePath(cx: cx + size * 0.02, top: size * 0.36, s: size * 0.56), with: .color(inner ?? (lit ? StreakArt.yellow : Color(hex: 0xE6E0D6))))
        }
        .frame(width: size * 0.8, height: size)
        .accessibilityHidden(true)
    }
}

/// The chunky lemon button of the streak screens: a darker edge under it, pressed down when tapped.
struct StreakButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(StreakArt.fig(18, .heavy))
            .foregroundStyle(BW.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(BW.lemon, in: .rect(cornerRadius: 18))
            .background(Color(hex: 0xD2B23A), in: .rect(cornerRadius: 18).offset(y: configuration.isPressed ? 1 : 4))
            .offset(y: configuration.isPressed ? 3 : 0)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}
