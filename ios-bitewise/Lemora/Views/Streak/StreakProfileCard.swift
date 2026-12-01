import SwiftUI

/// The Profile streak card: orange with Zesty in the lit flame when today is done; cream with the flame unlit and the
/// swipes left when not. Tapping it opens the streak page.
struct StreakProfileCard: View {
    @Environment(AppStore.self) private var store

    private var level: String {
        switch GrowthStage.forDays(store.wiseStreakDays) {
        case .sprout: lemoraText("Wise level", fr: "Niveau Sage", es: "Nivel Sabio")
        case .plant: lemoraText("Savvy level", fr: "Niveau Futé", es: "Nivel Astuto")
        case .lemon: lemoraText("Master level", fr: "Niveau Maître", es: "Nivel Maestro")
        }
    }

    var body: some View {
        let days = store.wiseStreakDays, done = store.streakTodayDone
        let left = max(1, store.streakSwipeGoal - store.streakSwipesToday)
        let title = days == 1 ? lemoraText("1 day streak", fr: "1 jour de série", es: "1 día de racha")
                              : lemoraText("\(days) day streak", fr: "\(days) jours de série", es: "\(days) días de racha")
        let best = max(store.bestWiseStreak, days)
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(done ? Color.white.opacity(0.28) : Color.white).frame(width: 64, height: 64)
                FlameZestyView(size: 54, lit: done, shadow: false, animated: false)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(StreakArt.fig(20, .heavy))
                    .foregroundStyle(done ? Color.white : BW.ink)
                if done {
                    Text("\(level) · " + lemoraText("Best \(best) days", fr: "Record \(best) jours", es: "Récord \(best) días"))
                        .font(StreakArt.fig(14, .semibold))
                        .foregroundStyle(Color.white.opacity(0.9))
                } else {
                    (Text(lemoraText("Swipe ", fr: "Swipe ", es: "Desliza ")).foregroundStyle(StreakArt.sub)
                     + Text(left == 1 ? lemoraText("1 more recipe", fr: "1 recette de plus", es: "1 receta más")
                                      : lemoraText("\(left) more recipes", fr: "\(left) recettes de plus", es: "\(left) recetas más")).foregroundStyle(StreakArt.orangeDeep)
                     + Text(days == 0 ? lemoraText(" to start one", fr: " pour en lancer une", es: " para empezar una")
                                      : lemoraText(" to keep it", fr: " pour la garder", es: " para mantenerla")).foregroundStyle(StreakArt.sub))
                        .font(StreakArt.fig(14, .semibold))
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.headline.weight(.bold)).foregroundStyle(done ? Color.white : BW.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .background(LinearGradient(colors: done ? [StreakArt.litTop, StreakArt.litBottom] : [StreakArt.unlitTop, StreakArt.unlitBottom],
                                   startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 28))
        .shadow(color: done ? Color(hex: 0xFF8C00).opacity(0.22) : BW.ink.opacity(0.06), radius: 12, y: 4)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
