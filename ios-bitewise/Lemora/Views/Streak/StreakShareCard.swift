import SwiftUI

/// The square image "Share my streak" sends: Zesty on fire (the artwork, Resources/Streak/streak_share_art) with the
/// count in its pill and the wordmark, written here so the number and the language are always right. 360 x 360 points.
struct StreakShareCard: View {
    let days: Int

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(uiImage: UIImage(named: "streak_share_art") ?? UIImage())
                .resizable()
                .frame(width: 360, height: 360)
            line(lemoraText("I'm on a", fr: "Je suis à", es: "Llevo"), top: 49)
            Text("\(days)")
                .font(StreakArt.fig(92, .black))
                .tracking(-1.8)
                .foregroundStyle(.white)
                .padding(.horizontal, 26)
                .frame(minWidth: 120, minHeight: 100, maxHeight: 100)
                .background(Capsule().fill(Color(hex: 0xF08700)))
                .overlay(Capsule().stroke(Color(hex: 0xE27D00), lineWidth: 3))
                .offset(x: 18, y: 92)
            line(days == 1 ? lemoraText("day recipe", fr: "jour de", es: "día de") : lemoraText("day recipe", fr: "jours de", es: "días de"), top: 207)
            line(lemoraText("streak!", fr: "série !", es: "racha!"), top: 241)
            LemoraWordmark(size: 30, color: .white)
                .opacity(0.85)
                .offset(x: 24, y: 306)
        }
        .frame(width: 360, height: 360, alignment: .topLeading)
        .clipped()
    }

    private func line(_ text: String, top: CGFloat) -> some View {
        Text(text)
            .font(StreakArt.fig(28, .heavy))
            .foregroundStyle(.white)
            .offset(x: 26, y: top)
    }
}
