import SwiftUI

/// The streak page, just the streak: Zesty in the flame with the count, the week, then either how far the next goal is
/// and a button to share it (today done), or how many swipes are left today and a button back to swiping (not yet).
/// A day counts once 10 recipes are swiped (see StreakGoal.swift).
struct StreaksView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var shareImage: Image?

    private static let milestones = [3, 7, 14, 30]

    private var days: Int { store.wiseStreakDays }
    private var done: Bool { store.streakTodayDone }
    private var goal: Int { store.streakSwipeGoal }
    private var swiped: Int { min(store.streakSwipesToday, goal) }
    private var nextGoal: Int { Self.milestones.first { $0 > days } ?? (days / 30 + 1) * 30 }

    var body: some View {
        VStack(spacing: 16) {
            hero
            weekRow
            if done { goalProgress } else { swipeProgress }
            Spacer(minLength: 12)
            bottomButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StreakArt.cream.ignoresSafeArea())
        .navigationTitle(lemoraText("Your streak", fr: "Ta série", es: "Tu racha"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            store.track("streak_opened", ["days": String(days), "done_today": done ? "1" : "0"])
            store.registerStreakSwipe()   // counts today if the goal was already reached (e.g. before an update)
            renderShareCard()
        }
    }

    // MARK: The streak card

    private var hero: some View {
        VStack(spacing: 0) {
            FlameZestyView(size: 112, lit: done, ember: done)
                .padding(.top, 14)
            Text("\(days)")
                .font(StreakArt.fig(92, .black))
                .tracking(-1.8)
                .monospacedDigit()
                .foregroundStyle(LinearGradient(colors: done ? [Color(hex: 0xFFF7CC), Color(hex: 0xFFD645)] : [Color(hex: 0xFFB54D), Color(hex: 0xFF8A00)],
                                                startPoint: .top, endPoint: .bottom))
                .contentTransition(.numericText())
                .padding(.top, -16)
            Text(days == 1 ? lemoraText("day streak", fr: "jour de série", es: "día de racha") : lemoraText("day streak", fr: "jours de série", es: "días de racha"))
                .font(StreakArt.fig(22, .heavy))
                .foregroundStyle(done ? Color(hex: 0xFFF6DE) : StreakArt.orangeDeep)
                .padding(.top, -8)
            message
                .font(StreakArt.fig(15, .semibold))
                .multilineTextAlignment(.center)
                .padding(.top, 6)
                .padding(.horizontal, 18)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 20)
        .background(LinearGradient(colors: done ? [StreakArt.litTop, StreakArt.litBottom] : [StreakArt.unlitTop, StreakArt.unlitBottom],
                                   startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 34))
        .shadow(color: done ? Color(hex: 0xFF8C00).opacity(0.28) : BW.ink.opacity(0.06), radius: 18, y: 6)
        .accessibilityElement(children: .combine)
    }

    private var message: Text {
        if done {
            return Text(lemoraText("See you tomorrow for day \(days + 1).", fr: "À demain pour le jour \(days + 1).", es: "Nos vemos mañana para el día \(days + 1)."))
                .foregroundStyle(Color.white.opacity(0.92))
        }
        let left = max(1, goal - store.streakSwipesToday)
        let more = Text(left == 1 ? lemoraText("1 more recipe", fr: "1 recette de plus", es: "1 receta más")
                                  : lemoraText("\(left) more recipes", fr: "\(left) recettes de plus", es: "\(left) recetas más"))
            .foregroundStyle(StreakArt.orangeDeep)
        let swipe = Text(lemoraText("Swipe ", fr: "Swipe ", es: "Desliza ")).foregroundStyle(StreakArt.sub)
        let end = days == 0
            ? lemoraText(" to start your streak.", fr: " pour lancer ta série.", es: " para empezar tu racha.")
            : lemoraText(" to make it \(days + 1).", fr: " pour passer à \(days + 1).", es: " para llegar a \(days + 1).")
        return swipe + more + Text(end).foregroundStyle(StreakArt.sub)
    }

    // MARK: The week

    private var weekRow: some View {
        let week = store.wiseWeek
        return HStack(spacing: 0) {
            ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                VStack(spacing: 8) {
                    Text(day.label)
                        .font(StreakArt.fig(15, day.isToday ? .heavy : .bold))
                        .foregroundStyle(day.isToday ? StreakArt.orange : StreakArt.soft)
                    dot(active: day.active, today: day.isToday)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .background(.white, in: .rect(cornerRadius: 26))
        .shadow(color: BW.ink.opacity(0.07), radius: 10, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(lemoraText("This week: \(week.filter(\.active).count) of 7 days",
                                            fr: "Cette semaine : \(week.filter(\.active).count) jours sur 7",
                                            es: "Esta semana: \(week.filter(\.active).count) de 7 días")))
    }

    private func dot(active: Bool, today: Bool) -> some View {
        ZStack {
            if today { Circle().fill(StreakArt.orange.opacity(0.14)).frame(width: 44, height: 44) }
            if active {
                Circle().fill(StreakArt.orange).frame(width: 34, height: 34)
                StreakArt.checkPath(x: 17, y: 17)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 34, height: 34)
            } else if today {
                Circle().fill(.white).frame(width: 34, height: 34)
                Circle().strokeBorder(StreakArt.orange, lineWidth: 2.6).frame(width: 34, height: 34)
                FlameGlyph(size: 18, outer: Color(hex: 0xFFD39A), inner: Color(hex: 0xFFD39A))
            } else {
                Circle().fill(StreakArt.future).frame(width: 34, height: 34)
            }
        }
        .frame(width: 44, height: 44)
    }

    // MARK: Under the week: the swipes left today, or the next goal

    private var swipeProgress: some View {
        VStack(spacing: 12) {
            (Text(lemoraText("\(swiped) of \(goal)", fr: "\(swiped) sur \(goal)", es: "\(swiped) de \(goal)")).foregroundStyle(BW.ink)
             + Text(lemoraText(" recipes swiped today", fr: " recettes swipées aujourd'hui", es: " recetas deslizadas hoy")).foregroundStyle(StreakArt.sub))
                .font(StreakArt.fig(15, .bold))
            HStack(spacing: 5) {
                ForEach(0..<goal, id: \.self) { i in
                    Capsule()
                        .fill(i < swiped ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xFFB23A), Color(hex: 0xFF9000)], startPoint: .top, endPoint: .bottom))
                                         : AnyShapeStyle(StreakArt.track))
                        .frame(height: 12)
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }

    private var goalProgress: some View {
        let left = nextGoal - days, progress = CGFloat(days) / CGFloat(nextGoal)
        let lead = left == 1 ? lemoraText("1 more day", fr: "Encore 1 jour", es: "1 día más") : lemoraText("\(left) more days", fr: "Encore \(left) jours", es: "\(left) días más")
        let rest = lemoraText(" to your \(nextGoal)-day goal", fr: " avant ton objectif de \(nextGoal) jours", es: " para tu meta de \(nextGoal) días")
        return VStack(spacing: 8) {
            (Text(lead).foregroundStyle(StreakArt.orangeDeep) + Text(rest).foregroundStyle(StreakArt.sub))
                .font(StreakArt.fig(15, .bold))
            GeometryReader { geo in
                let w = geo.size.width, fx = max(12, w * progress)
                ZStack(alignment: .leading) {
                    Capsule().fill(StreakArt.track)
                    Capsule().fill(LinearGradient(colors: [Color(hex: 0xFFC83A), StreakArt.orange], startPoint: .leading, endPoint: .trailing))
                        .frame(width: fx)
                }
                .frame(height: 12)
                .position(x: w / 2, y: 18)
                ZStack {
                    Circle().fill(Color(hex: 0xFFAA28).opacity(0.25)).frame(width: 36, height: 36)
                    Circle().fill(Color(hex: 0xFFF3A3)).overlay(Circle().stroke(.white, lineWidth: 2)).frame(width: 26, height: 26)
                    FlameGlyph(size: 19).offset(y: -1)
                }
                .position(x: fx, y: 18)
            }
            .frame(height: 36)
            .padding(.horizontal, 20)
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }

    // MARK: The one button

    @ViewBuilder
    private var bottomButton: some View {
        if done {
            if let shareImage {
                ShareLink(item: shareImage, preview: SharePreview(lemoraText("My Lemora streak", fr: "Ma série Lemora", es: "Mi racha en Lemora"), image: shareImage)) {
                    Text(lemoraText("Share my streak", fr: "Partager ma série", es: "Compartir mi racha"))
                }
                .buttonStyle(StreakButtonStyle())
            }
        } else {
            Button(lemoraText("Keep swiping", fr: "Continuer à swiper", es: "Seguir deslizando")) {
                NotificationCenter.default.post(name: .lemoraShowDiscover, object: nil)
                dismiss()
            }
            .buttonStyle(StreakButtonStyle())
        }
    }

    @MainActor
    private func renderShareCard() {
        let renderer = ImageRenderer(content: StreakShareCard(days: days))
        renderer.scale = 3
        if let ui = renderer.uiImage { shareImage = Image(uiImage: ui) }
    }
}

extension AppStore {
    private static let streakKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Today counts for the streak (10 recipes swiped, see StreakGoal.swift).
    var streakTodayDone: Bool {
        data.activeDays.contains(Self.streakKeyFormatter.string(from: .now))
    }

    /// Longest run of consecutive active days ever.
    var bestWiseStreak: Int {
        let f = Self.streakKeyFormatter
        let dates = Set(data.activeDays).compactMap { f.date(from: $0) }.sorted()
        let cal = Calendar(identifier: .gregorian)
        var best = 0, run = 0
        var prev: Date? = nil
        for d in dates {
            if let p = prev, let next = cal.date(byAdding: .day, value: 1, to: p), cal.isDate(next, inSameDayAs: d) {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            prev = d
        }
        return best
    }
}
