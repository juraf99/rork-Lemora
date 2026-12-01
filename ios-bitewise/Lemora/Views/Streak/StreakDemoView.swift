#if DEBUG
import SwiftUI

/// Debug builds only: shows the streak screens with sample data, to check them in the simulator without an account.
/// Launch arguments: `-streakDemo celebrate | page-done | page-todo | profile | profile-todo | cards`.
struct StreakDemoView: View {
    static var launchMode: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-streakDemo"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    let mode: String
    @Environment(AppStore.self) private var store
    @State private var ready = false
    @State private var celebration: StreakCelebration?

    var body: some View {
        ZStack {
            StreakArt.cream.ignoresSafeArea()   // always there, so onAppear fires and seeds the sample data
            if ready {
                switch mode {
                case "celebrate": celebrate
                case "cards": cards
                case "profile", "profile-todo": List { Section { StreakProfileCard().listRowInsets(EdgeInsets()).listRowBackground(Color.clear) } }.scrollContentBackground(.hidden)
                default: NavigationStack { StreaksView() }
                }
            }
        }
        .onAppear(perform: seed)
    }

    private var celebrate: some View {
        ZStack {
            BW.canvas.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 8) {
                LemoraWordmark(size: 44)
                Text("Good morning! Your 10th recipe of the day.").font(.bw(.subheadline, weight: .regular)).foregroundStyle(BW.inkSecondary)
                RoundedRectangle(cornerRadius: 28).fill(BW.leafSoft).frame(height: 420).padding(.top, 24)
                Spacer()
            }
            .padding(20)
        }
        .overlay {
            if let celebration {
                StreakCelebrationView(model: celebration) { self.celebration = nil }
            }
        }
        .onAppear {
            let week = store.wiseWeek
            celebration = StreakCelebration(from: 20, to: 21, dayLabels: week.map(\.label), todayIndex: week.firstIndex(where: \.isToday) ?? 3)
        }
    }

    private var cards: some View {
        VStack(spacing: 28) {
            HStack(spacing: 16) { StreakPill(days: 21, lit: true); StreakPill(days: 20, lit: false) }
            HStack(spacing: 24) { FlameZestyView(size: 112, lit: true, ember: true); FlameZestyView(size: 112, lit: false) }
            StreakShareCard(days: 21).scaleEffect(0.8).frame(width: 288, height: 288)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StreakArt.cream)
    }

    /// A 20-day run up to yesterday. "page-done", "profile" and "cards" also count today (10 swipes); "page-todo" has 6 swipes today.
    private func seed() {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"
        let cal = Calendar.current
        var keys = (1...20).compactMap { cal.date(byAdding: .day, value: -$0, to: .now).map { f.string(from: $0) } }
        let todayDone = !["page-todo", "profile-todo", "celebrate"].contains(mode)
        if todayDone { keys.append(f.string(from: .now)) }
        let swipesToday = ["page-todo", "profile-todo"].contains(mode) ? 3 : (mode == "celebrate" ? 9 : 10)
        store.mutate { d in
            d.activeDays = keys
            d.swipes.removeAll { cal.isDateInToday($0.timestamp) }
            for i in 0..<swipesToday {
                d.swipes.append(SwipeEvent(recipeId: "demo-\(i)", direction: .like, timestamp: .now, engineVersion: "demo",
                                           positionInSession: i, reasonCodes: [], wasCalibration: false))
            }
        }
        ready = true
    }
}
#endif
